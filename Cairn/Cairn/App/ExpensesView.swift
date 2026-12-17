import SwiftUI

struct ExpensesView: View {
    @EnvironmentObject var data: AppData
    @State private var thisMonth = true
    @State private var showAdd = false
    @State private var pendingDeleteIDs: [UUID]?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Range", selection: $thisMonth) {
                        Text("This month").tag(true)
                        Text("All time").tag(false)
                    }.pickerStyle(.segmented)
                    .accessibilityLabel("Expense range")
                    LabeledContent("Total", value: money(data.expenseTotal(thisMonthOnly: thisMonth)))
                        .font(.headline)
                }

                let byCat = data.expenseByCategory(thisMonthOnly: thisMonth)
                if !byCat.isEmpty {
                    Section("By category") {
                        ForEach(byCat, id: \.0) { cat, total in
                            HStack {
                                Label(cat.label, systemImage: cat.symbol)
                                Spacer()
                                Text(money(total)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Entries") {
                    let list = data.expenseList(thisMonthOnly: thisMonth)
                    if list.isEmpty {
                        Label("No expenses yet — tap + to add your first one.", systemImage: "indianrupeesign.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(list) { e in
                        HStack {
                            Label(e.category.label, systemImage: e.category.symbol)
                            VStack(alignment: .leading) {
                                if !e.note.isEmpty { Text(e.note) }
                                Text(e.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(money(e.amount))
                        }
                    }
                    .onDelete { idx in
                        let list = data.expenseList(thisMonthOnly: thisMonth)
                        pendingDeleteIDs = idx.map { list[$0].id }
                    }
                }
            }
            .navigationTitle("Expenses")
            .toolbar {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add expense")
            }
            .sheet(isPresented: $showAdd) { AddExpenseSheet() }
            .confirmationDialog("Delete expense?",
                                isPresented: Binding(
                                    get: { pendingDeleteIDs != nil },
                                    set: { if !$0 { pendingDeleteIDs = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let ids = pendingDeleteIDs {
                        data.expenses.removeAll { ids.contains($0.id) }
                    }
                    pendingDeleteIDs = nil
                }
                Button("Cancel", role: .cancel) { pendingDeleteIDs = nil }
            } message: {
                Text("This expense will be permanently deleted.")
            }
        }
    }

    private func money(_ v: Double) -> String { v.formatted(.currency(code: "INR")) }
}

struct AddExpenseSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var category: ExpenseCategory = .fuel
    @State private var amount = ""
    @State private var note = ""
    @State private var date = Date()
    @FocusState private var amountFocused: Bool

    private var parsedAmount: Double? { NumberParsing.positiveDouble(amount) }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Category", selection: $category) {
                    ForEach(ExpenseCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                TextField("Amount (₹)", text: $amount)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                if !amount.isEmpty && parsedAmount == nil {
                    Label("Enter an amount greater than 0.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.Colour.error)
                        .font(DesignTokens.Typography.status)
                }
                TextField("Note", text: $note)
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }
            .navigationTitle("Add expense")
            .interactiveDismissDisabled(!amount.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let parsedAmount else { return }
                        data.expenses.append(Expense(date: date, category: category,
                                                     amount: parsedAmount, note: note))
                        dismiss()
                    }.disabled(parsedAmount == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { amountFocused = false }
                }
            }
        }
    }
}

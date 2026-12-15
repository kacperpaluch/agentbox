import SwiftUI
import SkillboxCore

struct MCPManagedFieldRow: View {
    @Binding var field: MCPManagedField
    let literal: Bool
    @State private var revealed = false
    let onDelete: () -> Void
    var body: some View {
        HStack {
            Picker("Miejsce", selection: $field.location) {
                Text("Zmienna").tag(MCPImportField.Location.environment)
                Text("Nagłówek").tag(MCPImportField.Location.header)
            }
            .labelsHidden().frame(width: 105)
            TextField("Nazwa", text: $field.key).labelsHidden().frame(minWidth: 120)
            if literal && !revealed {
                SecureField("Wartość", text: $field.value).labelsHidden()
            } else {
                TextField("Wartość lub ${ZMIENNA}", text: $field.value).labelsHidden()
            }
            if literal {
                Button(revealed ? "Ukryj wartość" : "Pokaż wartość", systemImage: revealed ? "eye.slash" : "eye") { revealed.toggle() }
                    .labelStyle(.iconOnly)
            }
            Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
        }
    }
}

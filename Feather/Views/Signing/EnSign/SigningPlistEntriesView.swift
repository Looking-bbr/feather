import SwiftUI

struct SigningPlistEntriesView: View {
	@Binding var options: Options
	@State private var _key = ""
	@State private var _value = ""
	@State private var _type: Options.PlistEntry.ValueType = .string
	
	var body: some View {
		Form {
			Section {
				TextField("键（Key）", text: $_key)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
				Picker("类型", selection: $_type) {
					ForEach(Options.PlistEntry.ValueType.allCases, id: \.self) { t in
						Text(t.rawValue).tag(t)
					}
				}
				if _type == .bool {
					Toggle("值", isOn: Binding(
						get: { _value == "true" },
						set: { _value = $0 ? "true" : "false" }
					))
				} else {
					TextField("值（Value）", text: $_value)
						.textInputAutocapitalization(.never)
						.autocorrectionDisabled()
						.keyboardType(_type == .number ? .decimalPad : .default)
				}
				Button("添加") {
					let k = _key.trimmingCharacters(in: .whitespaces)
					guard !k.isEmpty else { return }
					options.customPlistEntries.removeAll { $0.key == k }
					options.customPlistEntries.append(.init(key: k, type: _type, value: _type == .bool && _value.isEmpty ? "false" : _value))
					_key = ""; _value = ""
				}
				.disabled(_key.trimmingCharacters(in: .whitespaces).isEmpty)
			} header: {
				Text("新增")
			} footer: {
				Text("同名键会覆盖 Info.plist 里原有的值。")
			}
			
			if !options.customPlistEntries.isEmpty {
				Section("已添加") {
					ForEach(options.customPlistEntries) { e in
						VStack(alignment: .leading, spacing: 2) {
							Text(e.key).font(.body.monospaced())
							Text("\(e.type.rawValue)：\(e.value)").font(.footnote).foregroundColor(.secondary)
						}
					}
					.onDelete { options.customPlistEntries.remove(atOffsets: $0) }
				}
			}
		}
		.navigationTitle("添加 Key - Value")
	}
}

import SwiftUI

struct LanguageSettingsView: View {
	static let key = "EnSign.appLanguage"
	static let options: [(code: String, name: String)] = [
		("system", "跟随系统"),
		("zh-Hans", "简体中文"),
		("zh-Hant", "繁體中文"),
		("en", "English")
	]
	
	static func currentName() -> String {
		let code = UserDefaults.standard.string(forKey: key) ?? "zh-Hans"
		return options.first(where: { $0.code == code })?.name ?? "简体中文"
	}
	
	@AppStorage(LanguageSettingsView.key) private var _code: String = "zh-Hans"
	@State private var _showRestart = false
	
	var body: some View {
		Form {
			Section {
				ForEach(Self.options, id: \.code) { opt in
					Button {
						_code = opt.code
						if opt.code == "system" {
							UserDefaults.standard.removeObject(forKey: "AppleLanguages")
						} else {
							UserDefaults.standard.set([opt.code], forKey: "AppleLanguages")
						}
						_showRestart = true
					} label: {
						HStack {
							Text(opt.name).foregroundColor(.primary)
							Spacer()
							if _code == opt.code {
								Image(systemName: "checkmark").foregroundColor(.accentColor)
							}
						}
					}
				}
			} footer: {
				Text("切换语言后需要重新打开应用才会生效。")
			}
		}
		.navigationTitle("语言配置")
		.alert("重新打开应用", isPresented: $_showRestart) {
			Button("立即退出", role: .destructive) { exit(0) }
			Button("稍后", role: .cancel) {}
		} message: {
			Text("语言将在下次打开应用时生效。")
		}
	}
}

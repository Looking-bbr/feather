//
//  SigningOptionsSharedView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningOptionsView: View {
	@Binding var options: Options
	var temporaryOptions: Options?
	@State private var _help: HelpItem?
	
	struct HelpItem: Identifiable {
		let id = UUID()
		let title: String
		let message: String
	}
	
	// MARK: Body
	var body: some View {
		_ensignSection()
		_iconFixSection()
		
		if (temporaryOptions == nil) {
			NBSection(.localized("Protection")) {
				_toggle(
					.localized("PPQ Protection"),
					systemImage: "shield",
					isOn: $options.ppqProtection,
					temporaryValue: temporaryOptions?.ppqProtection
				)
			} footer: {
				Text(.localized("Enabling any protection will append a random string to the bundleidentifiers of the apps you sign, this is to ensure your Apple ID does not get flagged by Apple. However, when using a signing service you can ignore this."))
			}
		}
		
		NBSection(.localized("General")) {
			Self.picker(
				.localized("Appearance"),
				systemImage: "paintpalette",
				selection: $options.appAppearance,
				values: Options.AppAppearance.allCases
			)
			
			Self.picker(
				.localized("Minimum Requirement"),
				systemImage: "ruler",
				selection: $options.minimumAppRequirement,
				values: Options.MinimumAppRequirement.allCases
			)
		}
		
		if (temporaryOptions == nil) {
			NBSection(.localized("Tweaks")) {
				Self.picker(
					.localized("Injection Path"),
					systemImage: "doc.badge.gearshape",
					selection: $options.injectPath,
					values: Options.InjectPath.allCases
				)
				
				Self.picker(
					.localized("Injection Folder"),
					systemImage: "folder.badge.gearshape",
					selection: $options.injectFolder,
					values: Options.InjectFolder.allCases
				)
				
				_toggle(
					.localized("Inject into Extensions"),
					systemImage: "syringe",
					isOn: $options.injectIntoExtensions,
					temporaryValue: temporaryOptions?.injectIntoExtensions
				)
			}
		}
		
		NBSection("签名修复") {
			_toggle(
				"修复文件上传（Info.plist）",
				systemImage: "doc.badge.ellipsis",
				isOn: $options.fileImportFix,
				temporaryValue: temporaryOptions?.fileImportFix
			)
			
			_toggle(
				"修复文件上传（注入插件）",
				systemImage: "syringe.fill",
				isOn: $options.injectFileImportFixDylib,
				temporaryValue: temporaryOptions?.injectFileImportFixDylib
			)
			
			_toggle(
				"钥匙串隔离",
				systemImage: "key.horizontal",
				isOn: $options.keychainIsolation,
				temporaryValue: temporaryOptions?.keychainIsolation
			)
			
			Stepper(value: $options.batchCloneCount, in: 1...50) {
				Label {
					Text(options.batchCloneCount <= 1 ? "批量多开：关闭" : "批量多开：\(options.batchCloneCount) 个副本")
				} icon: {
					Image(systemName: "square.on.square")
				}
			}
		} footer: {
			Text("文件选择器修复会写入 LSSupportsOpeningDocumentsInPlace = NO 并开启 UIFileSharingEnabled；注入 FileImportFixPro 会让文件选择器强制以拷贝方式导入。钥匙串隔离按描述文件里的实际授权前缀生成独立的 keychain-access-groups，并移除 platformFamily 等共享组。批量多开会为每个副本生成独立的 Bundle ID 和钥匙串组。")
		}
		
		NBSection(.localized("App Features")) {
			_toggle(
				.localized("iPad Fullscreen"),
				systemImage: "ipad.landscape",
				isOn: $options.ipadFullscreen,
				temporaryValue: temporaryOptions?.ipadFullscreen
			)
		}
		
		Section {
			_toggle(
				.localized("Force Localize"),
				systemImage: "character.bubble",
				isOn: $options.changeLanguageFilesForCustomDisplayName,
				temporaryValue: temporaryOptions?.changeLanguageFilesForCustomDisplayName
			)
		} footer: {
			Text(.localized("By default, localized titles for the app won't be changed, however this option overrides it."))
		}
		
		NBSection(.localized("Post Signing")) {
			_toggle(
				.localized("Install After Signing"),
				systemImage: "arrow.down.circle",
				isOn: $options.post_installAppAfterSigned,
				temporaryValue: temporaryOptions?.post_installAppAfterSigned
			)
			_toggle(
				.localized("Delete After Signing"),
				systemImage: "trash",
				isOn: $options.post_deleteAppAfterSigned,
				temporaryValue: temporaryOptions?.post_deleteAppAfterSigned
			)
		} footer: {
			Text(.localized("This will delete your imported application after signing, to save on using unneeded space."))
		}
		
		Section {
			_toggle(
				.localized("Merge Entitlements"),
				systemImage: "doc.plaintext",
				isOn: $options.mergeEntitlements,
				temporaryValue: temporaryOptions?.mergeEntitlements
			).disabled(options.appEntitlementsFile != nil)
		} footer: {
			Text(.localized("This option merges entitlements with the embedded entitlements from the app you're signing."))
		}
		
		NBSection(.localized("Experiments")) {			
			_toggle(
				.localized("Replace Substrate with ElleKit"),
				systemImage: "pencil",
				isOn: $options.experiment_replaceSubstrateWithEllekit,
				temporaryValue: temporaryOptions?.experiment_replaceSubstrateWithEllekit
			)
			
			_toggle(
				.localized("Disable Liquid Glass"),
				systemImage: "18.circle",
				isOn: $options.experiment_disableLiquidGlass,
				temporaryValue: temporaryOptions?.experiment_disableLiquidGlass
			).disabled(options.experiment_supportLiquidGlass)
		} footer: {
			Text(.localized("This option force converts apps to try to use the new liquid glass redesign iOS 26 introduced, this may not work for all applications due to differing frameworks."))
		}
	}
	
	// MARK: EnSign 风格签名配置
	
	@ViewBuilder
	private func _ensignSection() -> some View {
		Section {
			_helpToggle("移除所有插件 App", isOn: $options.removePlugins,
				help: "删除 PlugIns 和 Extensions 里的所有扩展（小组件、通知扩展、分享扩展等）。描述文件不支持这些扩展时可避免安装失败。")
			_helpToggle("移除所有手表 App", isOn: $options.removeWatch,
				help: "删除 Watch 目录里的 Apple Watch 应用，避免缺少对应描述文件导致安装报错。")
			_helpToggle("移除应用组权限", isOn: $options.removeAppGroups,
				help: "签名时去掉 com.apple.security.application-groups（App Groups）权限。描述文件没有对应 App Groups 时，可解决安装失败或启动闪退。")
			_helpToggle("修改版本限制为: iOS 10.0", isOn: Binding(
				get: { options.minimumAppRequirement == .v10 },
				set: { options.minimumAppRequirement = $0 ? .v10 : .default }
			), help: "把 Info.plist 的 MinimumOSVersion 改为 10.0，绕过系统版本过低无法安装的限制。只改安装限制，App 用到新系统功能时仍可能无法运行。")
			_helpToggle("移除设备限制", isOn: $options.removeDeviceLimits,
				help: "UIDeviceFamily 改为 iPhone + iPad，并删除 UIRequiredDeviceCapabilities、UISupportedDevices，让仅限 iPad 或特定机型的 App 也能安装。")
			_helpToggle("移除应用跳转", isOn: $options.removeURLScheme,
				help: "删除 CFBundleURLTypes（URL Scheme），避免和已安装的原版 App 抢跳转。")
			_helpToggle("强制开启高刷", isOn: $options.proMotion,
				help: "写入 CADisableMinimumFrameDurationOnPhone，允许 App 在 ProMotion 屏幕上使用 120Hz。")
			_helpToggle("游戏模式增强", isOn: $options.gameMode,
				help: "写入 GCSupportsGameMode，让系统对该 App 启用游戏模式。")
			_helpToggle("强开液态玻璃", isOn: $options.experiment_supportLiquidGlass,
				help: "尝试让 App 使用 iOS 26 的液态玻璃界面，部分 App 可能不生效。")
				.disabled(options.experiment_disableLiquidGlass)
			_helpToggle("开启文件访问", isOn: Binding(
				get: { options.fileSharing && options.itunesFileSharing },
				set: { options.fileSharing = $0; options.itunesFileSharing = $0 }
			), help: "开启 UIFileSharingEnabled 和 UISupportsDocumentBrowser，可以在“文件”App 里看到该 App 的文档目录。")
			HStack {
				_helpLabel("自动修改越狱依赖",
					help: "把注入插件和包内库里引用的越狱 Substrate 路径改为包内的 ElleKit。有根：处理 /Library、/usr/lib 路径；无根：同时处理 /var/jb 路径；关闭：不修改。")
				Spacer()
				Picker("", selection: $options.jailbreakDependency) {
					ForEach(Options.JailbreakDependency.allCases, id: \.self) { v in
						Text(v.localizedDescription).tag(v)
					}
				}
				.pickerStyle(.segmented)
				.fixedSize()
			}
			_helpToggle("仅修改配置，不签名", isOn: Binding(
				get: { options.signingOption == .onlyModify },
				set: { options.signingOption = $0 ? .onlyModify : .default }
			), help: "只修改 Info.plist、文件和注入等配置，不进行签名。适合交给其他工具签名。")
			_helpToggle("签名后移除描述文件", isOn: $options.removeProvisioning,
				help: "删除包内的 embedded.mobileprovision。默认关闭，只有给 TrollStore 安装时才需要打开。")
		}
		.alert(item: $_help) { item in
			Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("知道了")))
		}
	}
	
	@ViewBuilder
	private func _iconFixSection() -> some View {
		Section {
			Toggle(isOn: $options.fixDarkIcon) {
				VStack(alignment: .leading, spacing: 3) {
					Text("修复深色图标")
					Text("移除 UIPrerenderedIcon，恢复 iOS 18 自动深浅色切换")
						.font(.footnote)
						.foregroundColor(.secondary)
				}
			}
			Toggle(isOn: $options.fixWhiteIcon) {
				VStack(alignment: .leading, spacing: 3) {
					Text("修复白色图标")
					Text("重写图标参照，修复装上后图标变白色")
						.font(.footnote)
						.foregroundColor(.secondary)
				}
			}
		} header: {
			Label("图标修复", systemImage: "app.badge")
		}
	}
	
	@ViewBuilder
	private func _helpLabel(_ title: String, help: String) -> some View {
		HStack(spacing: 6) {
			Text(title)
			Button {
				_help = HelpItem(title: title, message: help)
			} label: {
				Image(systemName: "questionmark.circle")
					.foregroundColor(.accentColor)
			}
			.buttonStyle(.borderless)
		}
	}
	
	@ViewBuilder
	private func _helpToggle(_ title: String, isOn: Binding<Bool>, help: String) -> some View {
		Toggle(isOn: isOn) {
			_helpLabel(title, help: help)
		}
	}
	
	@ViewBuilder
	static func picker<SelectionValue: Hashable, T: Hashable & LocalizedDescribable>(
		_ title: String,
		systemImage: String,
		selection: Binding<SelectionValue>,
		values: [T]
	) -> some View {
		Picker(selection: selection) {
			ForEach(values, id: \.self) { value in
				Text(value.localizedDescription)
			}
		} label: {
			Label(title, systemImage: systemImage)
		}
	}
	
	@ViewBuilder
	private func _toggle(
		_ title: String,
		systemImage: String,
		isOn: Binding<Bool>,
		temporaryValue: Bool? = nil
	) -> some View {
		Toggle(isOn: isOn) {
			Label {
				if let tempValue = temporaryValue, tempValue != isOn.wrappedValue {
					Text(title).bold()
				} else {
					Text(title)
				}
			} icon: {
				Image(systemName: systemImage)
			}
		}
	}
}

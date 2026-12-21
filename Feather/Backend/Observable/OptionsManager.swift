//
//  OptionsManager.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import Foundation
import UIKit

// MARK: - OptionsManager
class OptionsManager: ObservableObject {
	static let shared = OptionsManager()
	
	private let _key = "signing_options"
	
	@Published var options: Options {
		didSet {
			saveOptions()
		}
	}
	
	init() {
		let defaults = Options.defaultOptions
		
		if let data = UserDefaults.standard.data(forKey: _key) {
			do {
				let savedDict = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
				
				let defaultData = try JSONEncoder().encode(defaults)
				var mergedDict = try JSONSerialization.jsonObject(with: defaultData) as? [String: Any] ?? [:]

				for (key, value) in savedDict {
					mergedDict[key] = value
				}
				
				let mergedData = try JSONSerialization.data(withJSONObject: mergedDict)
				var decoded = try JSONDecoder().decode(Options.self, from: mergedData)
				// 一次性迁移：“修复文件上传”改为默认关闭
				if !UserDefaults.standard.bool(forKey: "EnSign.fileFixDefaultOffMigrated") {
					decoded.fileImportFix = false
					decoded.injectFileImportFixDylib = false
					UserDefaults.standard.set(true, forKey: "EnSign.fileFixDefaultOffMigrated")
				}
				// 旧的“移除 Watch App / 扩展”合并开关拆分为两个独立开关
				if decoded.removeExtensions {
					decoded.removePlugins = true
					decoded.removeWatch = true
					decoded.removeExtensions = false
				}
				self.options = decoded
				return
			} catch {
				print("Failed to decode or merge options, falling back to defaults :/ \(error)")
			}
		}
		
		self.options = defaults
		
		if let encoded = try? JSONEncoder().encode(defaults) {
			UserDefaults.standard.set(encoded, forKey: _key)
		}
	}
	
	/// Saves options
	func saveOptions() {
		if let encoded = try? JSONEncoder().encode(options) {
			UserDefaults.standard.set(encoded, forKey: _key)
		}
	}
}

// MARK: - Options
struct Options: Codable, Equatable {
	
	// MARK: Pre Modifications
	
	/// App name
	var appName: String?
	/// App version
	var appVersion: String?
	/// App bundle identifer
	var appIdentifier: String?
	/// App entitlements
	var appEntitlementsFile: URL?
	/// App apparence (i.e. Light/Dark/Default)
	var appAppearance: AppAppearance
	/// App minimum iOS requirement (i.e. iOS 11.0)
	var minimumAppRequirement: MinimumAppRequirement
	/// Signing options
	var signingOption: SigningOption
	
	// MARK: Options
	
	/// Inject path (i.e. `@rpath`)
	var injectPath: InjectPath
	/// Inject folder (i.e. `Frameworks/`)
	var injectFolder: InjectFolder
	/// Random string appended to the app identifier
	var ppqString: String
	/// Basic protection against PPQ
	var ppqProtection: Bool
	/// (Better) protection against PPQ
	var dynamicProtection: Bool
	/// App identifiers list which matches and replaces
	var identifiers: [String: String]
	/// App name list which matches and replaces
	var displayNames: [String: String]
	/// Array of files (`.dylib`, `.deb` ) to extract and inject
	var injectionFiles: [URL]
	/// Mach-o load paths to remove (i.e. `@executable_path/demo1.dylib`)
	var disInjectionFiles: [String]
	/// App files to remove from (i.e. `Frameworks/CydiaSubstrate.framework`)
	var removeFiles: [String]
	/// If app should have filesharing forcefully enabled
	var fileSharing: Bool
	/// If app should have iTunes filesharing forcefully enabled
	var itunesFileSharing: Bool
	/// If app should have Pro Motion enabled (may not be needed)
	var proMotion: Bool
	/// If app should have Game Mode enabled
	var gameMode: Bool
	/// If app should use fullscreen (iPad mainly)
	var ipadFullscreen: Bool
	/// If app shouldn't have URL Schemes
	var removeURLScheme: Bool
	/// If app should not include a `embedded.mobileprovision` (useful for JB detection)
	var removeProvisioning: Bool
	/// Forcefully rename string files for App name
	var changeLanguageFilesForCustomDisplayName: Bool
	/// If tweaks should be injected into all app extensions (PlugIns and Extensions)
	var injectIntoExtensions: Bool
	/// If app should merge entitlements with the binary.
	var mergeEntitlements: Bool
	
	// MARK: EnSign 修复项
	
	/// 文件选择器修复：写入 LSSupportsOpeningDocumentsInPlace = false、UIFileSharingEnabled = true
	var fileImportFix: Bool
	/// 注入内置 FileImportFixPro.dylib
	var injectFileImportFixDylib: Bool
	/// 钥匙串隔离：按描述文件实际授权前缀为每个包生成独立的 keychain-access-groups
	var keychainIsolation: Bool
	/// 移除 Watch App / PlugIns / Extensions
	var removeExtensions: Bool
	/// 批量多开数量（1 = 关闭）
	var batchCloneCount: Int
	/// 自定义 Info.plist 键值
	var customPlistEntries: [PlistEntry]
	/// 移除所有插件 App（PlugIns / Extensions）
	var removePlugins: Bool
	/// 移除所有手表 App（Watch）
	var removeWatch: Bool
	/// 移除应用组权限（com.apple.security.application-groups）
	var removeAppGroups: Bool
	/// 移除设备限制（UIDeviceFamily / UIRequiredDeviceCapabilities / UISupportedDevices）
	var removeDeviceLimits: Bool
	/// 修复深色图标：移除 UIPrerenderedIcon
	var fixDarkIcon: Bool
	/// 修复白色图标：重写图标参照
	var fixWhiteIcon: Bool
	/// 自动修改越狱依赖：有根 / 无根 / 关闭
	var jailbreakDependency: JailbreakDependency
	/// 替换包内文件：相对路径 -> 新文件
	var replaceFiles: [String: URL]
	/// 添加文件到包内：相对路径 -> 新文件
	var addFiles: [String: URL]

	// MARK: Experiments
	
	/// Modifies app to support liquid glass
	var experiment_supportLiquidGlass: Bool
	/// Modifies app to disable liquid glass
	var experiment_disableLiquidGlass: Bool
	/// Modifies application to use ElleKit instead of CydiaSubstrate
	var experiment_replaceSubstrateWithEllekit: Bool
	
	// MARK: Post Modifications
	
	var post_installAppAfterSigned: Bool
	/// This will delete your imported application after signing, to save on using unneeded space.
	var post_deleteAppAfterSigned: Bool
	
	// MARK: - Defaults
	static let defaultOptions = Options(
		
		// MARK: Pre Modifications
		
		appAppearance: .default,
		minimumAppRequirement: .default,
		signingOption: .default,
		
		// MARK: Options
		
		injectPath: .executable_path,
		injectFolder: .frameworks,
		ppqString: randomString(),
		ppqProtection: false,
		dynamicProtection: false,
		identifiers: [:],
		displayNames: [:],
		injectionFiles: [],
		disInjectionFiles: [],
		removeFiles: [],
		fileSharing: false,
		itunesFileSharing: false,
		proMotion: false,
		gameMode: false,
		ipadFullscreen: false,
		removeURLScheme: false,
		removeProvisioning: false,
		changeLanguageFilesForCustomDisplayName: false,
		injectIntoExtensions: false,
		mergeEntitlements: false,
		
		// MARK: EnSign 修复项
		
		fileImportFix: false,
		injectFileImportFixDylib: false,
		keychainIsolation: false,
		removeExtensions: false,
		batchCloneCount: 1,
		customPlistEntries: [],
		removePlugins: false,
		removeWatch: false,
		removeAppGroups: false,
		removeDeviceLimits: false,
		fixDarkIcon: false,
		fixWhiteIcon: false,
		jailbreakDependency: .rootless,
		replaceFiles: [:],
		addFiles: [:],
		
		// MARK: Experiments
		
		experiment_supportLiquidGlass: false,
		experiment_disableLiquidGlass: false,
		experiment_replaceSubstrateWithEllekit: false,
		
		// MARK: Post Modifications
		
		post_installAppAfterSigned: false,
		post_deleteAppAfterSigned: false
	)
	
	struct PlistEntry: Codable, Hashable, Identifiable {
		var id = UUID()
		var key: String
		var type: ValueType
		var value: String
		
		enum ValueType: String, Codable, CaseIterable {
			case string = "字符串"
			case bool = "布尔"
			case number = "数字"
		}
		
		var plistValue: Any {
			switch type {
			case .string: return value
			case .bool: return ["true", "yes", "1", "是"].contains(value.lowercased())
			case .number:
				if let i = Int(value) { return i }
				return Double(value) ?? 0
			}
		}
	}
	
	// MARK: duplicate values are not recommended!

	enum AppAppearance: String, Codable, CaseIterable, LocalizedDescribable {
		case `default`
		case light = "Light"
		case dark = "Dark"

		var localizedDescription: String {
			switch self {
			case .default: .localized("Default")
			case .light: .localized("Light")
			case .dark: .localized("Dark")
			}
		}
	}

	enum JailbreakDependency: String, Codable, CaseIterable, LocalizedDescribable {
		case rootful
		case rootless
		case off

		var localizedDescription: String {
			switch self {
			case .rootful: "有根"
			case .rootless: "无根"
			case .off: "关闭"
			}
		}
	}

	enum MinimumAppRequirement: String, Codable, CaseIterable, LocalizedDescribable {
		case `default`
		case v16 = "16.0"
		case v15 = "15.0"
		case v14 = "14.0"
		case v13 = "13.0"
		case v12 = "12.0"
		case v10 = "10.0"

		var localizedDescription: String {
			switch self {
			case .default: .localized("Default")
			case .v16: "16.0"
			case .v15: "15.0"
			case .v14: "14.0"
			case .v13: "13.0"
			case .v12: "12.0"
			case .v10: "10.0"
			}
		}
	}
	
	enum SigningOption: String, Codable, CaseIterable, LocalizedDescribable {
		case `default`
		case onlyModify
//		case adhoc

		var localizedDescription: String {
			switch self {
			case .default: .localized("Default")
			case .onlyModify: .localized("Modify")
//			case .adhoc: .localized("Ad-hoc")
			}
		}
	}
	
	enum InjectPath: String, Codable, CaseIterable, LocalizedDescribable {
		case executable_path = "@executable_path"
		case rpath = "@rpath"
	}
	
	enum InjectFolder: String, Codable, CaseIterable, LocalizedDescribable {
		case root = "/"
		case frameworks = "/Frameworks/"
	}
	
	/// Default random value for `ppqString`
	static func randomString() -> String {
		String((0..<6).compactMap { _ in UUID().uuidString.randomElement() })
	}
}

// MARK: - LocalizedDescribable

protocol LocalizedDescribable {
	var localizedDescription: String { get }
}

extension LocalizedDescribable where Self: RawRepresentable, RawValue == String {
	var localizedDescription: String {
		let localized = NSLocalizedString(self.rawValue, comment: "")
		return localized == self.rawValue ? self.rawValue : localized
	}
}

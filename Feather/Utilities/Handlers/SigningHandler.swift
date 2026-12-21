//
//  SigningHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import ZsignC
import UIKit
import OSLog

final class SigningHandler: NSObject {
	private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private var _movedAppPath: URL?
	// using uuid string is the best way to find the
	// app we want to sign, it does not matter what
	// type of app it is
	private var _app: AppInfoPresentable
	private var _options: Options
	private let _uniqueWorkDir: URL
	// the options struct is not gonna decode these so
	// we're just going to do this. If appicon is not
	// specified, we're not going to modify the app
	// icon. If the cert pair is not there, fallback
	// to adhoc signing (if the option is on, otherwise
	// throw an error
	var appIcon: UIImage?
	var appCertificate: CertificatePair?
	
	init(app: AppInfoPresentable, options: Options = OptionsManager.shared.options) {
		self._app = app
		self._options = options
		self._uniqueWorkDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherSigning_\(_uuid)", isDirectory: true)
		super.init()
	}
	
	func copy() async throws {
		guard let appUrl = Storage.shared.getAppDirectory(for: _app) else {
			throw SigningFileHandlerError.appNotFound
		}

		try _fileManager.createDirectoryIfNeeded(at: _uniqueWorkDir)
		SignLog.add("创建缓存文件夹")
		
		let movedAppURL = _uniqueWorkDir.appendingPathComponent(appUrl.lastPathComponent)
		
		try _fileManager.copyItem(at: appUrl, to: movedAppURL)
		_movedAppPath = movedAppURL
		SignLog.add("拷贝完成：\(appUrl.lastPathComponent)")
		SignLog.setProgress(0.15)
		Logger.misc.info("[\(self._uuid)] Moved Payload to: \(movedAppURL.path)")
	}
	
	func modify() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		guard
			let infoDictionary = NSDictionary(
				contentsOf: movedAppPath.appendingPathComponent("Info.plist")
			)!.mutableCopy() as? NSMutableDictionary
		else {
			throw SigningFileHandlerError.infoPlistNotFound
		}
		SignLog.add("读取应用信息")
		
		if
			let identifier = _options.appIdentifier,
			let oldIdentifier = infoDictionary["CFBundleIdentifier"] as? String
		{
			try await _modifyPluginIdentifiers(old: oldIdentifier, new: identifier, for: movedAppPath)
		}
		
		try await _modifyDict(using: infoDictionary, with: _options, to: movedAppPath)
		
		if let icon = appIcon {
			try await _modifyDict(using: infoDictionary, for: icon, to: movedAppPath)
		}
		
		if let name = _options.appName {
			try await _modifyLocalesForName(name, for: movedAppPath)
		}
		
		if !_options.removeFiles.isEmpty {
			try await _removeFiles(for: movedAppPath, from: _options.removeFiles)
			SignLog.add("删除包内文件：\(_options.removeFiles.count) 个")
		}
		if !_options.replaceFiles.isEmpty { SignLog.add("替换包内文件：\(_options.replaceFiles.count) 个") }
		if !_options.addFiles.isEmpty { SignLog.add("添加包内文件：\(_options.addFiles.count) 个") }
		
		for (rel, src) in _options.replaceFiles.merging(_options.addFiles, uniquingKeysWith: { a, _ in a }) {
			let dest = movedAppPath.appendingPathComponent(rel)
			try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
			if FileManager.default.fileExists(atPath: dest.path) {
				try FileManager.default.removeItem(at: dest)
			}
			try FileManager.default.copyItem(at: src, to: dest)
		}
		
		try await _removePresetFiles(for: movedAppPath)
		try await _removeWatchIfNeeded(for: movedAppPath)
		
		if _options.removeExtensions || _options.removePlugins {
			SignLog.add("移除所有插件 App")
			for name in ["PlugIns", "Extensions"] {
				try _fileManager.removeFileIfNeeded(at: movedAppPath.appendingPathComponent(name))
			}
		}
		if _options.removeExtensions || _options.removeWatch {
			SignLog.add("移除所有手表 App")
			for name in ["Watch", "com.apple.WatchPlaceholder"] {
				try _fileManager.removeFileIfNeeded(at: movedAppPath.appendingPathComponent(name))
			}
		}
		
		if _options.injectFileImportFixDylib {
			_appendFileImportFixDylib()
		}
		
		if _options.experiment_supportLiquidGlass {
			try await _locateMachosAndChangeToSDK26(for: movedAppPath)
		}
		
		for file in _options.injectionFiles {
			SignLog.add("注入：\(file.lastPathComponent)")
		}
		SignLog.setProgress(0.45)
		
		if _options.experiment_replaceSubstrateWithEllekit {
			try await _inject(for: movedAppPath, with: _options)
		} else {
			if !_options.injectionFiles.isEmpty {
				try await _inject(for: movedAppPath, with: _options)
			}
		}
		
		// iOS "26" (19) needs special treatment
		try await _locateMachosAndFixupArm64eSlice(for: movedAppPath)
		
		if _options.jailbreakDependency != .off {
			SignLog.add("自动修改越狱依赖：\(_options.jailbreakDependency.localizedDescription)")
			TweakHandler.fixSubstrateDependencies(inBundle: movedAppPath, mode: _options.jailbreakDependency)
		}
		
		if
			(_options.mergeEntitlements || _options.keychainIsolation || _options.removeAppGroups) &&
			_options.appEntitlementsFile == nil
		{
			try await _mergeEntitlements(for: movedAppPath, with: _options)
		} else if _options.removeAppGroups, let userFile = _options.appEntitlementsFile {
			_stripAppGroups(fromEntitlementsFile: userFile)
		}
		
		if
			let ent = _options.appEntitlementsFile,
			let data = try? Data(contentsOf: ent),
			let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
		{
			if let groups = dict["keychain-access-groups"] as? [String] {
				let label = _options.keychainIsolation ? "钥匙串隔离" : "钥匙串组"
				SignLog.add(label + "：" + groups.joined(separator: ", "))
			}
			if _options.removeAppGroups { SignLog.add("移除应用组权限") }
		}
		
		let handler = ZsignHandler(appUrl: movedAppPath, options: _options, cert: appCertificate)
		try await handler.disinject()
		
		if
			_options.signingOption == .default,
			appCertificate != nil
		{
			SignLog.add("")
			SignLog.add("开始签名 (Mach-O / CodeDirectory / CMS)")
			SignLog.setProgress(0.55)
			let signStart = Date()
			try await handler.sign()
			SignLog.add("签名耗时：\(SignLog.duration(Date().timeIntervalSince(signStart)))")
			SignLog.setProgress(0.8)
//		} else if _options.signingOption == .adhoc {
//			try await handler.adhocSign()
		} else if _options.signingOption == .onlyModify {
			SignLog.add("仅修改配置，不签名")
		} else {
			throw SigningFileHandlerError.missingCertifcate
		}
		
		try await self.move()
		try await self.addToDatabase()
		
		if let error = handler.hadError {
			throw error
		}
	}
	
	func move() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		var destinationURL = try await _directory()
		
		try _fileManager.createDirectoryIfNeeded(at: destinationURL)
		
		destinationURL = destinationURL.appendingPathComponent(movedAppPath.lastPathComponent)
		
		try _fileManager.moveItem(at: movedAppPath, to: destinationURL)
		Logger.misc.info("[\(self._uuid)] Moved App to: \(destinationURL.path)")
		
		try? _fileManager.removeItem(at: _uniqueWorkDir)
	}
	
	func addToDatabase() async throws {
		let app = try await _directory()
		
		guard let appUrl = _fileManager.getPath(in: app, for: "app") else {
			return
		}
		
		await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
			let bundle = Bundle(url: appUrl)
			
			Storage.shared.addSigned(
				uuid: _uuid,
				source: _app.source,
				certificate: _options.signingOption != .default ? nil : appCertificate,
				appName: bundle?.name,
				appIdentifier: bundle?.bundleIdentifier,
				appVersion: bundle?.version,
				appIcon: bundle?.iconFileName
			) { _ in
				Logger.signing.info("[\(self._uuid)] Added to database")
				continuation.resume()
			}
		}
		
		Storage.shared.copySourceMetadata(
			from: _app.uuid,
			to: _uuid,
			kind: .signed
		)
	}
	
	private func _directory() async throws -> URL {
		// Documents/Feather/Signed/\(UUID)
		_fileManager.signed(_uuid)
	}
	
	func clean() async throws {
		try _fileManager.removeFileIfNeeded(at: _uniqueWorkDir)
	}
}

extension SigningHandler {
	private func _modifyDict(using infoDictionary: NSMutableDictionary, with options: Options, to app: URL) async throws {
		if options.fileSharing { SignLog.add("开启文件访问") }
		if options.itunesFileSharing { SignLog.add("开启 iTunes 文件共享") }
		if options.proMotion { SignLog.add("强制开启高刷") }
		if options.gameMode { SignLog.add("游戏模式增强") }
		if options.removeURLScheme { SignLog.add("移除应用跳转") }
		if options.removeDeviceLimits { SignLog.add("移除设备限制") }
		if options.minimumAppRequirement != .default { SignLog.add("修改版本限制为：iOS \(options.minimumAppRequirement.rawValue)") }
		if options.experiment_supportLiquidGlass { SignLog.add("强开液态玻璃") }
		if options.fileImportFix { SignLog.add("修复文件上传") }
		if options.fixDarkIcon { SignLog.add("修复深色图标") }
		if options.fixWhiteIcon { SignLog.add("修复白色图标") }
		if !options.customPlistEntries.isEmpty { SignLog.add("自定义 Key-Value：\(options.customPlistEntries.count) 项") }
		if options.fileSharing { infoDictionary.setObject(true, forKey: "UISupportsDocumentBrowser" as NSCopying) }
		if options.itunesFileSharing { infoDictionary.setObject(true, forKey: "UIFileSharingEnabled" as NSCopying) }
		if options.proMotion { infoDictionary.setObject(true, forKey: "CADisableMinimumFrameDurationOnPhone" as NSCopying) }
		if options.gameMode { infoDictionary.setObject(true, forKey: "GCSupportsGameMode" as NSCopying)}
		if options.ipadFullscreen { infoDictionary.setObject(true, forKey: "UIRequiresFullScreen" as NSCopying) }
		if options.removeURLScheme { infoDictionary.removeObject(forKey: "CFBundleURLTypes") }
		// 文件选择器修复（实测有效）
		if options.fileImportFix {
			infoDictionary.setObject(false, forKey: "LSSupportsOpeningDocumentsInPlace" as NSCopying)
			infoDictionary.setObject(true, forKey: "UIFileSharingEnabled" as NSCopying)
		}
		
		for entry in options.customPlistEntries where !entry.key.isEmpty {
			infoDictionary.setObject(entry.plistValue, forKey: entry.key as NSCopying)
		}
		
		if options.appAppearance != .default {
			infoDictionary.setObject(options.appAppearance.rawValue, forKey: "UIUserInterfaceStyle" as NSCopying)
		}
		if options.minimumAppRequirement != .default {
			infoDictionary.setObject(options.minimumAppRequirement.rawValue, forKey: "MinimumOSVersion" as NSCopying)
		}
		
		if options.experiment_disableLiquidGlass { infoDictionary.setObject(true, forKey: "UIDesignRequiresCompatibility" as NSCopying) }
		if options.experiment_supportLiquidGlass { infoDictionary.setObject(false, forKey: "UIDesignRequiresCompatibility" as NSCopying) }
		
		// useless crap
		if infoDictionary["UISupportedDevices"] != nil {
			infoDictionary.removeObject(forKey: "UISupportedDevices")
		}
		
		// 移除设备限制：iPhone / iPad 都可安装，去掉硬件能力要求
		if options.removeDeviceLimits {
			infoDictionary.setObject([1, 2], forKey: "UIDeviceFamily" as NSCopying)
			infoDictionary.removeObject(forKey: "UIRequiredDeviceCapabilities")
			infoDictionary.removeObject(forKey: "UIRequiredDeviceCapabilities~ipad")
			infoDictionary.removeObject(forKey: "UIRequiredDeviceCapabilities~iphone")
		}
		
		// 修复白色图标：按包内实际存在的图标文件重写图标参照
		if options.fixWhiteIcon {
			Self.rewriteIconReferences(in: infoDictionary, app: app)
		}
		
		// 修复深色图标：移除 UIPrerenderedIcon，恢复 iOS 18 自动深浅色
		if options.fixDarkIcon {
			Self.removePrerenderedIcon(from: infoDictionary)
		}
		
		// MARK: Prominant values
		
		if let customIdentifier = options.appIdentifier {
			infoDictionary.setObject(customIdentifier, forKey: "CFBundleIdentifier" as NSCopying)
		}
		if let customName = options.appName {
			infoDictionary.setObject(customName, forKey: "CFBundleDisplayName" as NSCopying)
			infoDictionary.setObject(customName, forKey: "CFBundleName" as NSCopying)
		}
		if let customVersion = options.appVersion {
			infoDictionary.setObject(customVersion, forKey: "CFBundleShortVersionString" as NSCopying)
			infoDictionary.setObject(customVersion, forKey: "CFBundleVersion" as NSCopying)
		}
		
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
		SignLog.add("写入 Info.plist")
		SignLog.setProgress(0.35)
	}
	
	private func _modifyDict(using infoDictionary: NSMutableDictionary, for image: UIImage, to app: URL) async throws {
		let imageSizes = [
			(width: 120, height: 120, name: "FRIcon60x60@2x.png"),
			(width: 152, height: 152, name: "FRIcon76x76@2x~ipad.png")
		]
		
		for imageSize in imageSizes {
			let resizedImage = image.resize(imageSize.width, imageSize.height)
			let imageData = resizedImage.pngData()
			let fileURL = app.appendingPathComponent(imageSize.name)
			
			try imageData?.write(to: fileURL)
		}
		
		let cfBundleIcons: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		let cfBundleIconsIpad: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60", "FRIcon76x76"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		infoDictionary["CFBundleIcons"] = cfBundleIcons
		infoDictionary["CFBundleIcons~ipad"] = cfBundleIconsIpad
		
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
	}
	
	private func _modifyLocalesForName(_ name: String, for app: URL) async throws {
		let localizationBundles = try _fileManager
			.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
			.filter { $0.pathExtension == "lproj" }
		
		localizationBundles.forEach { bundleURL in
			let plistURL = bundleURL.appendingPathComponent("InfoPlist.strings")
			
			guard
				_fileManager.fileExists(atPath: plistURL.path),
				let dictionary = NSMutableDictionary(contentsOf: plistURL)
			else {
				return
			}
			
			dictionary["CFBundleDisplayName"] = name
			dictionary.write(toFile: plistURL.path, atomically: true)
		}
	}
	
	private func _modifyPluginIdentifiers(
		old oldIdentifier: String,
		new newIdentifier: String,
		for app: URL
	) async throws {
		let pluginBundles = _enumerateFiles(at: app) {
			$0.hasSuffix(".app") || $0.hasSuffix(".appex")
		}
		
		for bundleURL in pluginBundles {
			let infoPlistURL = bundleURL.appendingPathComponent("Info.plist")
			
			guard let infoDict = NSDictionary(contentsOf: infoPlistURL)?.mutableCopy() as? NSMutableDictionary else {
				continue
			}
			
			var didChange = false
			
			// CFBundleIdentifier
			if let oldValue = infoDict["CFBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["CFBundleIdentifier"] = newValue
					didChange = true
				}
			}
			
			// WKCompanionAppBundleIdentifier
			if let oldValue = infoDict["WKCompanionAppBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["WKCompanionAppBundleIdentifier"] = newValue
					didChange = true
				}
			}
			if let extensionDict = (infoDict["NSExtension"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary {
				// NSExtension → NSExtensionAttributes → WKAppBundleIdentifier
				if
					let attributes = extensionDict["NSExtensionAttributes"] as? NSMutableDictionary,
					let oldValue = attributes["WKAppBundleIdentifier"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						attributes["WKAppBundleIdentifier"] = newValue
						didChange = true
					}
				}
                
				// NSExtension → NSExtensionFileProviderDocumentGroup
				if
					let oldValue = extensionDict["NSExtensionFileProviderDocumentGroup"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						extensionDict["NSExtensionFileProviderDocumentGroup"] = newValue
						didChange = true
					}
				}
                
				infoDict["NSExtension"] = extensionDict
			}
			
			if didChange {
				infoDict.write(to: infoPlistURL, atomically: true)
			}
		}
	}
	
	private func _removePresetFiles(for app: URL) async throws {
		var files = [
			"_CodeSignature", // Fallbaccck for some reason the locate doesnt work
			"embedded.mobileprovision", // Remove this because zsign doesn't replace it
			"com.apple.WatchPlaceholder", // Useless
			"SignedByEsign" // Useless
		].map {
			app.appendingPathComponent($0)
		}
		
		await files += try _locateCodeSignatureDirectories(for: app)
		
		for file in files {
			try _fileManager.removeFileIfNeeded(at: file)
		}
	}
	
	// horrible edge-case
	private func _removeWatchIfNeeded(for app: URL) async throws {
		let watchDir = app.appendingPathComponent("Watch")
		guard _fileManager.fileExists(atPath: watchDir.path) else { return }
		
		let contents = try _fileManager.contentsOfDirectory(at: watchDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
		
		for app in contents where app.pathExtension == "app" {
			let infoPlist = app.appendingPathComponent("Info.plist")
			if !_fileManager.fileExists(atPath: infoPlist.path) {
				try? _fileManager.removeItem(at: app)
			}
		}
	}
	
	/// 一键移除 Watch App / PlugIns / Extensions，避免缺少对应描述文件导致安装报错
	private func _removeWatchAndExtensions(for app: URL) async throws {
		for name in ["Watch", "PlugIns", "Extensions", "com.apple.WatchPlaceholder"] {
			try _fileManager.removeFileIfNeeded(at: app.appendingPathComponent(name))
		}
	}
	
	/// 把内置的 FileImportFixPro.dylib 加入注入列表
	private func _appendFileImportFixDylib() {
		guard let bundled = Bundle.main.url(forResource: "FileImportFixPro", withExtension: "dylib") else {
			Logger.misc.info("FileImportFixPro.dylib not found in the app bundle")
			return
		}
		if _options.injectionFiles.contains(where: { $0.lastPathComponent == "FileImportFixPro.dylib" }) {
			return
		}
		let tmpDir = _uniqueWorkDir.appendingPathComponent("builtin_tweaks", isDirectory: true)
		try? _fileManager.createDirectoryIfNeeded(at: tmpDir)
		let dest = tmpDir.appendingPathComponent("FileImportFixPro.dylib")
		try? _fileManager.removeFileIfNeeded(at: dest)
		do {
			try _fileManager.copyItem(at: bundled, to: dest)
			_options.injectionFiles.append(dest)
		} catch {
			Logger.misc.error("Failed to stage FileImportFixPro.dylib: \(error.localizedDescription)")
		}
	}
	
	private func _removeFiles(for app: URL, from appendingComponent: [String]) async throws {
		let filesToRemove = appendingComponent.map {
			app.appendingPathComponent($0)
		}
		
		for url in filesToRemove {
			try _fileManager.removeFileIfNeeded(at: url)
		}
	}
	
	private func _inject(for app: URL, with options: Options) async throws {
		let handler = TweakHandler(app: app, options: options)
		try await handler.getInputFiles()
	}
	
	private func _locateMachosAndChangeToSDK26(for app: URL) async throws {
		if let url = Bundle(url: app)?.executableURL {
			LCPatchMachOForSDK26(app.appendingPathComponent(url.relativePath).relativePath)
		}
	}
	
	private func _locateCodeSignatureDirectories(for app: URL) async throws -> [URL] {
		_enumerateFiles(at: app) { $0.hasSuffix("_CodeSignature") }
	}
	
	// this is mainly for CydiaSubstrate where it often contains legacy arm64e slices
	// which cause the app to crash when loaded on ios 26+,
	// avoids `(cpu type/subtype in slice (arm64e.old) does not match fat header (arm64e))`
	private func _locateMachosAndFixupArm64eSlice(for app: URL) async throws {
		let machoFiles = _enumerateFiles(at: app) {
			$0.hasSuffix(".dylib") || $0.hasSuffix(".framework")
		}
		
		for fileURL in machoFiles {
			switch fileURL.pathExtension {
			case "dylib":
				LCPatchMachOFixupARM64eSlice(fileURL.path)
			case "framework":
				if
					let bundle = Bundle(url: fileURL),
					let execURL = bundle.executableURL
				{
					LCPatchMachOFixupARM64eSlice(execURL.path)
				}
			default:
				continue
			}
		}
	}
	
	/// 从描述文件中读取钥匙串授权前缀。
	/// 优先级：Entitlements.keychain-access-groups 的实际前缀 → application-identifier 前缀
	/// → ApplicationIdentifierPrefix → TeamIdentifier。
	/// 老企业证书可能出现 TeamID（如 Y8PWC7RPQM）与授权前缀（如 8WS935F83D.*）不一致，
	/// 写错前缀会导致 iOS 安装时提示“无法验证其完整性”。
	static func keychainPrefix(from profile: Certificate) -> String {
		let ents: [String: Any] = (profile.Entitlements ?? [:]).mapValues { $0.value }
		func prefix(of value: String) -> String? {
			guard let dot = value.firstIndex(of: ".") else { return nil }
			let p = String(value[..<dot])
			return p.count == 10 ? p : nil
		}
		if let groups = ents["keychain-access-groups"] as? [Any] {
			for case let g as String in groups {
				if let p = prefix(of: g) { return p }
			}
		}
		if let appId = (ents["application-identifier"] as? String) ?? (ents["com.apple.application-identifier"] as? String),
		   let p = prefix(of: appId) {
			return p
		}
		if let p = profile.ApplicationIdentifierPrefix?.first, !p.isEmpty { return p }
		return profile.TeamIdentifier.first ?? ""
	}
	
	/// application-identifier 的前缀（同样从描述文件读取，不写死 TeamID）
	static func applicationIdentifierPrefix(from profile: Certificate) -> String {
		let ents: [String: Any] = (profile.Entitlements ?? [:]).mapValues { $0.value }
		if let appId = (ents["application-identifier"] as? String) ?? (ents["com.apple.application-identifier"] as? String),
		   let dot = appId.firstIndex(of: ".") {
			return String(appId[..<dot])
		}
		if let p = profile.ApplicationIdentifierPrefix?.first, !p.isEmpty { return p }
		return profile.TeamIdentifier.first ?? ""
	}
	
	private func _mergeEntitlements(for app: URL, with options: Options) async throws {
		guard
			let cert = self.appCertificate,
			let profile = CertificateReader(Storage.shared.getFile(.provision, from: cert)).decoded
		else {
			return
		}
		
		var binaryEntitlementsDict: [String: Any] = [:]
		if
			options.mergeEntitlements,
			let appBinPath = Bundle(url: app)?.executableURL,
			let binaryProfile = LCGetMachOEntitlements(appBinPath.path),
			let dict = (try? PropertyListSerialization.propertyList(from: binaryProfile, options: [], format: nil)) as? [String: Any]
		{
			binaryEntitlementsDict = dict
		}
		
		let keychainPrefix = Self.keychainPrefix(from: profile)
		let appIdPrefix = Self.applicationIdentifierPrefix(from: profile)
		let bundleIdentifier = options.appIdentifier ?? _app.identifier ?? ""
		
		var baseDictionary: [String: Any] = (profile.Entitlements ?? [:]).mapValues { $0.value }
		
		// 通配符（*）替换为新的 Bundle ID；application-identifier 与 keychain 单独处理
		if !bundleIdentifier.isEmpty {
			func replaceWildcards(in value: Any) -> Any {
				if let stringValue = value as? String {
					return stringValue.replacingOccurrences(of: "*", with: bundleIdentifier)
				} else if let arrayValue = value as? [Any] {
					return arrayValue.map { replaceWildcards(in: $0) }
				} else if let dictValue = value as? [String: Any] {
					return dictValue.mapValues { replaceWildcards(in: $0) }
				} else if let anyCodable = value as? AnyCodable {
					return AnyCodable(replaceWildcards(in: anyCodable.value))
				}
				return value
			}
			
			let skipped: Set<String> = [
				"com.apple.developer.associated-domains",
				"application-identifier",
				"com.apple.application-identifier",
				"keychain-access-groups",
				"com.apple.developer.team-identifier"
			]
			
			baseDictionary = baseDictionary.reduce(into: [:]) { result, entry in
				result[entry.key] = skipped.contains(entry.key) ? entry.value : replaceWildcards(in: entry.value)
			}
			
			// application-identifier 与描述文件前缀对齐（兼容通配符与老旧前缀企业证书）
			if !appIdPrefix.isEmpty {
				let profileAppId = (baseDictionary["application-identifier"] as? String) ?? "\(appIdPrefix).*"
				let isWildcard = profileAppId.hasSuffix("*")
				let alignedAppId = isWildcard ? "\(appIdPrefix).\(bundleIdentifier)" : profileAppId
				baseDictionary["application-identifier"] = alignedAppId
				if baseDictionary["com.apple.application-identifier"] != nil {
					baseDictionary["com.apple.application-identifier"] = alignedAppId
				}
			}
		}
		
		// MARK: keychain-access-groups
		let prefixRegex = try NSRegularExpression(pattern: "^[A-Z0-9]{10}\\.")
		func hasTeamPrefix(_ group: String) -> Bool {
			prefixRegex.firstMatch(in: group, options: [], range: NSRange(location: 0, length: group.utf16.count)) != nil
		}
		
		if options.keychainIsolation && !keychainPrefix.isEmpty && !bundleIdentifier.isEmpty {
			// 隔离：只保留一个独立组（前缀.BundleID）。
			// 同时丢弃 TEAMID.platformFamily 这类多个 App 共享的第二钥匙串组，
			// 避免新副本未联网初始化时导致旧副本闪断 / 串号。
			// 批量多开时每个副本的 Bundle ID 不同，因此组也各不相同。
			baseDictionary["keychain-access-groups"] = ["\(keychainPrefix).\(bundleIdentifier)"]
		} else {
			var groups: [String] = []
			if let binaryGroups = binaryEntitlementsDict["keychain-access-groups"] as? [Any] {
				groups = binaryGroups.compactMap { $0 as? String }
			} else if let profileGroups = baseDictionary["keychain-access-groups"] as? [Any] {
				groups = profileGroups.compactMap { $0 as? String }
			}
			
			var seen = Set<String>()
			let updatedGroups: [String] = groups
				.filter { hasTeamPrefix($0) } // 去掉 com.apple.token 等不允许的组
				.map { group -> String in
					var suffix = String(group.dropFirst(11))
					if suffix == "*" || suffix.isEmpty { suffix = bundleIdentifier.isEmpty ? "*" : bundleIdentifier }
					return "\(keychainPrefix).\(suffix)"
				}
				.filter { seen.insert($0).inserted }
			
			if !updatedGroups.isEmpty {
				baseDictionary["keychain-access-groups"] = updatedGroups
			}
		}
		
		if options.removeAppGroups {
			baseDictionary.removeValue(forKey: "com.apple.security.application-groups")
		}
		
		let plistData = try PropertyListSerialization.data(
			fromPropertyList: baseDictionary,
			format: .xml,
			options: 0
		)
		
		let tempEntitlementsURL = _uniqueWorkDir
			.appendingPathComponent(UUID().uuidString)
			.appendingPathExtension("plist")
		
		try plistData.write(to: tempEntitlementsURL, options: .atomic)
		
		_options.appEntitlementsFile = tempEntitlementsURL
	}
	
	/// 从用户提供的 entitlements 文件里去掉 App Groups
	private func _stripAppGroups(fromEntitlementsFile url: URL) {
		guard
			let data = try? Data(contentsOf: url),
			var dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
			dict["com.apple.security.application-groups"] != nil
		else { return }
		dict.removeValue(forKey: "com.apple.security.application-groups")
		guard let out = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) else { return }
		let temp = _uniqueWorkDir.appendingPathComponent(UUID().uuidString).appendingPathExtension("plist")
		if (try? out.write(to: temp, options: .atomic)) != nil {
			_options.appEntitlementsFile = temp
		}
	}
	
	// MARK: 图标修复
	
	static func removePrerenderedIcon(from info: NSMutableDictionary) {
		info.removeObject(forKey: "UIPrerenderedIcon")
		for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
			guard let icons = (info[key] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary else { continue }
			if let primary = (icons["CFBundlePrimaryIcon"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary {
				primary.removeObject(forKey: "UIPrerenderedIcon")
				icons["CFBundlePrimaryIcon"] = primary
			}
			info[key] = icons
		}
	}
	
	static func rewriteIconReferences(in info: NSMutableDictionary, app: URL) {
		let fm = FileManager.default
		guard let files = try? fm.contentsOfDirectory(atPath: app.path) else { return }
		
		// 去掉 @2x/@3x/~ipad/.png 得到图标基础名
		func baseName(_ file: String) -> String {
			var name = (file as NSString).deletingPathExtension
			for suffix in ["~ipad", "~iphone"] where name.hasSuffix(suffix) {
				name = String(name.dropLast(suffix.count))
			}
			for suffix in ["@2x", "@3x"] where name.hasSuffix(suffix) {
				name = String(name.dropLast(suffix.count))
			}
			return name
		}
		
		// 现有参照里的名字
		var referenced = Set<String>()
		func collect(_ value: Any?) {
			if let s = value as? String { referenced.insert(baseName(s)) }
			else if let arr = value as? [Any] { arr.forEach { collect($0) } }
		}
		collect(info["CFBundleIconFile"])
		collect(info["CFBundleIconFiles"])
		for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
			let primary = (info[key] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
			collect(primary?["CFBundleIconFiles"])
			if let name = primary?["CFBundleIconName"] as? String { referenced.insert(name) }
		}
		
		let pngs = files.filter { $0.lowercased().hasSuffix(".png") }
		var iconBases: [String] = []
		for file in pngs {
			let base = baseName(file)
			let isIcon = base.lowercased().hasPrefix("appicon")
				|| referenced.contains(where: { !$0.isEmpty && base.hasPrefix($0) })
			if isIcon && !iconBases.contains(base) {
				iconBases.append(base)
			}
		}
		
		let hasAssetsCar = fm.fileExists(atPath: app.appendingPathComponent("Assets.car").path)
		let existingName = ((info["CFBundleIcons"] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any])?["CFBundleIconName"] as? String
		
		guard !iconBases.isEmpty || (hasAssetsCar && existingName != nil) else { return }
		iconBases.sort()
		
		for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
			let icons = ((info[key] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary) ?? NSMutableDictionary()
			let primary = ((icons["CFBundlePrimaryIcon"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary) ?? NSMutableDictionary()
			if !iconBases.isEmpty {
				primary["CFBundleIconFiles"] = iconBases
			}
			if hasAssetsCar, let existingName {
				primary["CFBundleIconName"] = existingName
			} else if !hasAssetsCar {
				primary.removeObject(forKey: "CFBundleIconName")
			}
			icons["CFBundlePrimaryIcon"] = primary
			info[key] = icons
		}
		if !iconBases.isEmpty {
			info["CFBundleIconFiles"] = iconBases
			info.removeObject(forKey: "CFBundleIconFile")
		}
	}
	
	private func _enumerateFiles(at base: URL, where predicate: (String) -> Bool) -> [URL] {
		guard let fileEnum = _fileManager.enumerator(atPath: base.path) else {
			return []
		}
		
		var results: [URL] = []
		
		while let file = fileEnum.nextObject() as? String {
			if predicate(file) {
				results.append(base.appendingPathComponent(file))
			}
		}
		
		return results
	}
}

enum SigningFileHandlerError: Error, LocalizedError {
	case appNotFound
	case infoPlistNotFound
	case missingCertifcate
	case disinjectFailed
	case signFailed
	
	var errorDescription: String? {
		switch self {
		case .appNotFound: "Unable to locate bundle path."
		case .infoPlistNotFound: "Unable to locate info.plist path."
		case .missingCertifcate: "No certificate was specified."
		case .disinjectFailed: "Removing mach-O load paths failed."
		case .signFailed: "Signing failed."
		}
	}
}

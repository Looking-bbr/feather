//
//  SigningProgressView.swift
//  Feather
//
//  易能签风格的签名进度页：实时日志、计时、分享、安装
//

import SwiftUI
import CoreData
import IDeviceSwift
import Security

// MARK: - Session
final class SignSession: ObservableObject, Identifiable {
	let id = UUID()
	enum Status: Equatable {
		case running
		case success
		case failure(String)
	}
	
	@Published var status: Status = .running
	@Published var startDate = Date()
	@Published var endDate: Date?
	@Published var packageURL: URL?
	@Published var isPackaging = false
	
	let appName: String
	let isBatch: Bool
	
	init(appName: String, isBatch: Bool) {
		self.appName = appName
		self.isBatch = isBatch
	}
	
	var elapsed: TimeInterval {
		(endDate ?? Date()).timeIntervalSince(startDate)
	}
}

// MARK: - View
struct SigningProgressView: View {
	@ObservedObject var session: SignSession
	@ObservedObject private var _log = SignLog.shared
	
	var autoInstall: Bool
	var onClose: () -> Void
	var onInstall: () -> Void
	
	@State private var _showDoneAlert = false
	@State private var _copied = false
	
	private var _title: String {
		switch session.status {
		case .running: return "正在处理"
		case .success: return "处理完成"
		case .failure: return "签名失败"
		}
	}
	
	var body: some View {
		NavigationView {
			VStack(spacing: 0) {
				_header()
				Divider()
				_logList()
				Divider()
				_bottomBar()
			}
			.navigationTitle(_title)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .navigationBarLeading) {
					Button("关闭") { onClose() }
						.disabled(session.status == .running)
				}
				ToolbarItem(placement: .navigationBarTrailing) {
					Button {
						UIPasteboard.general.string = _log.lines.joined(separator: "\n")
						UINotificationFeedbackGenerator().notificationOccurred(.success)
						_copied = true
					} label: {
						Image(systemName: _copied ? "checkmark" : "doc.on.doc")
					}
				}
			}
			.alert("签名完成", isPresented: $_showDoneAlert) {
				Button("取消", role: .cancel) {}
				Button("安装") { onInstall() }
			} message: {
				Text("您想现在安装吗？稍后您仍可以点击下方的“分享”或“安装”按钮进行操作。")
			}
			.onChange(of: session.status) { status in
				guard status == .success else { return }
				if session.isBatch { return }
				if autoInstall {
					onInstall()
				} else {
					_showDoneAlert = true
				}
			}
		}
		.navigationViewStyle(.stack)
	}
	
	// MARK: Header
	@ViewBuilder
	private func _header() -> some View {
		VStack(spacing: 12) {
			HStack(spacing: 12) {
				Group {
					switch session.status {
					case .running:
						ProgressView()
							.frame(width: 32, height: 32)
					case .success:
						Image(systemName: "checkmark.circle.fill")
							.font(.system(size: 32))
							.foregroundColor(.green)
					case .failure:
						Image(systemName: "xmark.circle.fill")
							.font(.system(size: 32))
							.foregroundColor(.red)
					}
				}
				VStack(alignment: .leading, spacing: 2) {
					Text(_statusText)
						.font(.headline)
					Text(session.appName)
						.font(.subheadline)
						.foregroundColor(.secondary)
						.lineLimit(1)
				}
				Spacer()
				TimelineView(.periodic(from: .now, by: 0.1)) { _ in
					Text(SignLog.duration(session.elapsed))
						.font(.system(.subheadline, design: .monospaced))
						.foregroundColor(.secondary)
				}
			}
			ProgressView(value: session.status == .running ? max(0.03, _log.progress) : 1.0)
				.tint(_barColor)
				.animation(.easeInOut(duration: 0.45), value: _log.progress)
				.animation(.easeInOut(duration: 0.45), value: session.status)
		}
		.padding()
	}
	
	private var _statusText: String {
		switch session.status {
		case .running: return session.isPackaging ? "正在打包" : "正在签名"
		case .success: return "完成"
		case .failure: return "失败"
		}
	}
	
	private var _barColor: Color {
		switch session.status {
		case .running: return .accentColor
		case .success: return .green
		case .failure: return .red
		}
	}
	
	// MARK: Log
	@ViewBuilder
	private func _logList() -> some View {
		ScrollViewReader { proxy in
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 4) {
					ForEach(Array(_log.lines.enumerated()), id: \.offset) { index, line in
						Text(line.isEmpty ? " " : line)
							.font(.system(.footnote, design: .monospaced))
							.foregroundColor(line.hasPrefix("签名失败") ? .red : (line.hasPrefix("=====") ? .secondary : .primary))
							.frame(maxWidth: .infinity, alignment: .leading)
							.textSelection(.enabled)
							.id(index)
							.transition(.opacity.combined(with: .move(edge: .bottom)))
					}
				}
				.padding()
				.animation(.easeOut(duration: 0.2), value: _log.lines.count)
			}
			.onChange(of: _log.lines.count) { count in
				guard count > 0 else { return }
				withAnimation { proxy.scrollTo(count - 1, anchor: .bottom) }
			}
		}
	}
	
	// MARK: Bottom
	@ViewBuilder
	private func _bottomBar() -> some View {
		HStack(spacing: 10) {
			Text(session.packageURL?.lastPathComponent ?? (session.isBatch ? "批量多开副本在“已签名”中查看" : " "))
				.font(.footnote)
				.foregroundColor(.secondary)
				.lineLimit(1)
				.truncationMode(.middle)
			Spacer(minLength: 0)
			if !session.isBatch {
				Button {
					if let url = session.packageURL {
						UIActivityViewController.show(activityItems: [url])
					}
				} label: {
					Label("分享", systemImage: "square.and.arrow.up")
						.font(.subheadline.weight(.semibold))
						.padding(.horizontal, 16)
						.padding(.vertical, 10)
						.background(Color(.secondarySystemFill))
						.clipShape(Capsule())
				}
				.buttonStyle(.plain)
				.disabled(session.packageURL == nil)
				
				Button {
					onInstall()
				} label: {
					Label("安装", systemImage: "square.and.arrow.down")
						.font(.subheadline.weight(.semibold))
						.foregroundColor(.white)
						.padding(.horizontal, 16)
						.padding(.vertical, 10)
						.background(Color.accentColor)
						.clipShape(Capsule())
				}
				.buttonStyle(.plain)
				.disabled(session.status != .success)
			}
		}
		.padding()
		.opacity(session.status == .running ? 0.5 : 1)
	}
}

// MARK: - Helpers
enum SignProgressHelper {
	static func deviceModel() -> String {
		var info = utsname()
		uname(&info)
		let mirror = Mirror(reflecting: info.machine)
		let id = mirror.children.reduce(into: "") { result, element in
			if let value = element.value as? Int8, value != 0 {
				result.append(Character(UnicodeScalar(UInt8(bitPattern: value))))
			}
		}
		return id.isEmpty ? UIDevice.current.model : id
	}
	
	static func writeHeader(app: AppInfoPresentable, options: Options, cert: CertificatePair?) {
		let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
		SignLog.add("======= 系统 =======")
		SignLog.add("小白签 V\(appVersion)")
		SignLog.add("iOS \(UIDevice.current.systemVersion)")
		SignLog.add("设备型号：\(deviceModel())")
		SignLog.add("")
		SignLog.add("======= 应用信息 =======")
		SignLog.add("软件名称：\(options.appName ?? app.name ?? "未知")")
		SignLog.add("BundleId：\(options.appIdentifier ?? app.identifier ?? "未知")")
		SignLog.add("版本：\(options.appVersion ?? app.version ?? "未知")")
		if let cert {
			let decoded = Storage.shared.getProvisionFileDecoded(for: cert)
			var name = decoded?.Name ?? cert.nickname ?? "未知"
			if
				let der = decoded?.DeveloperCertificates?.first,
				let sec = SecCertificateCreateWithData(nil, der as CFData),
				let summary = SecCertificateCopySubjectSummary(sec) as String?
			{
				name = summary
			}
			SignLog.add("证书：\(name)")
			let validity: String
			if cert.revoked == true {
				validity = "已吊销"
			} else if (cert.expiration ?? .distantPast) <= Date() {
				validity = "已过期"
			} else {
				validity = "有效"
			}
			SignLog.add("证书有效性：\(validity)")
		} else {
			SignLog.add("证书：无")
		}
		if options.batchCloneCount > 1 {
			SignLog.add("批量多开：\(options.batchCloneCount) 个副本")
		}
		SignLog.add("")
		SignLog.add("==================")
	}
	
	/// 最新一个已签名应用
	static func latestSigned() -> Signed? {
		let request = NSFetchRequest<Signed>(entityName: "Signed")
		request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
		request.fetchLimit = 1
		return (try? Storage.shared.context.fetch(request))?.first
	}
	
	static func compressionName() -> String {
		switch ArchiveHandler.getCompressionLevel() {
		case 0: return "Best Speed"
		default: return "Level \(ArchiveHandler.getCompressionLevel())"
		}
	}
	
	/// 签名完成后自动打包成 IPA，返回导出文件
	@MainActor
	static func package(app: Signed, fileName: String) async -> URL? {
		let viewModel = InstallerStatusViewModel(isIdevice: false)
		let handler = ArchiveHandler(app: app, viewModel: viewModel)
		SignLog.setProgress(0.85)
		SignLog.add("")
		SignLog.add("开始打包：\(fileName)")
		SignLog.add("打包方式：\(compressionName())")
		let start = Date()
		do {
			try await handler.move()
			let ipa = try await handler.archive()
			let dir = FileManager.default.temporaryDirectory
				.appendingPathComponent("EnSignExport_\(UUID().uuidString)", isDirectory: true)
			try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
			let dest = dir.appendingPathComponent(fileName)
			try FileManager.default.moveItem(at: ipa, to: dest)
			SignLog.add("打包耗时：\(SignLog.duration(Date().timeIntervalSince(start)))")
			let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
			SignLog.add("打包后大小：\(SignLog.size(size))")
			SignLog.setProgress(0.97)
			return dest
		} catch {
			SignLog.add("打包失败：\(error.localizedDescription)")
			return nil
		}
	}
}

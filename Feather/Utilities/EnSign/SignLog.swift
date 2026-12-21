//
//  SignLog.swift
//  Feather
//
//  签名进度页的实时日志
//

import Foundation
import Combine

final class SignLog: ObservableObject {
	static let shared = SignLog()
	
	@Published var lines: [String] = []
	@Published var progress: Double = 0
	
	/// 推进进度（只前进不后退）
	static func setProgress(_ value: Double) {
		DispatchQueue.main.async {
			if value > shared.progress { shared.progress = min(value, 1) }
		}
	}
	
	// MARK: 历史日志（运行日志页面）
	
	static var logsDirectory: URL {
		let dir = URL.documentsDirectory.appendingPathComponent("EnSignLogs", isDirectory: true)
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		return dir
	}
	
	/// 把本次签名日志保存为文件（在所有日志追加完成后执行）
	static func saveSession(appName: String, success: Bool) {
		DispatchQueue.main.async {
			let df = DateFormatter()
			df.dateFormat = "yyyyMMdd_HHmmss"
			let safeName = appName.replacingOccurrences(of: "/", with: "_")
			let status = success ? "成功" : "失败"
			let name = df.string(from: Date()) + "_" + status + "_" + safeName + ".log"
			let text = shared.lines.joined(separator: "\n")
			try? text.write(to: logsDirectory.appendingPathComponent(name), atomically: true, encoding: .utf8)
		}
	}
	
	/// 线程安全地追加一行（按调用顺序追加到主线程）
	static func add(_ line: String) {
		DispatchQueue.main.async {
			shared.lines.append(line)
		}
	}
	
	static func reset() {
		DispatchQueue.main.async {
			shared.lines.removeAll()
		}
	}
	
	static func duration(_ seconds: TimeInterval) -> String {
		String(format: "%.2fs", seconds)
	}
	
	static func size(_ bytes: Int64) -> String {
		ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
	}
}

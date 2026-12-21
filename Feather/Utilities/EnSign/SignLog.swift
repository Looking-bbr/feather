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

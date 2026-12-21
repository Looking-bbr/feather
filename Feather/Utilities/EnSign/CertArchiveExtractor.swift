import Foundation
import SWCompression
import Unrar

/// 从压缩包里找出证书文件（p12 / mobileprovision / 密码 txt）
enum CertArchiveExtractor {
	struct CertSet: Identifiable {
		let id = UUID()
		var folder: String
		var p12: URL
		var provision: URL
		var password: String?
	}
	
	enum ExtractError: LocalizedError {
		case unsupported, notFound
		var errorDescription: String? {
			switch self {
			case .unsupported: return "不支持的压缩格式"
			case .notFound: return "压缩包里没有找到 .p12 和 .mobileprovision"
			}
		}
	}
	
	static func extract(_ archive: URL) throws -> [CertSet] {
		let out = FileManager.default.temporaryDirectory
			.appendingPathComponent("EnSignCertImport", isDirectory: true)
			.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
		
		let name = archive.lastPathComponent.lowercased()
		var files: [(String, Data)] = []
		
		func write(_ path: String, _ data: Data) {
			let clean = path.split(separator: "/").filter { $0 != ".." }.joined(separator: "/")
			guard !clean.isEmpty, !clean.hasPrefix("__MACOSX") else { return }
			files.append((clean, data))
		}
		
		if name.hasSuffix(".rar") {
			let rar = try Archive(fileURL: archive)
			for e in try rar.entries() where !e.directory {
				write(e.fileName.replacingOccurrences(of: "\\", with: "/"), try rar.extract(e))
			}
		} else {
			let data = try Data(contentsOf: archive)
			var tarData: Data?
			if name.hasSuffix(".zip") {
				for e in try ZipContainer.open(container: data) where e.info.type == .regular {
					if let d = e.data { write(e.info.name, d) }
				}
			} else if name.hasSuffix(".7z") {
				for e in try SevenZipContainer.open(container: data) where e.info.type == .regular {
					if let d = e.data { write(e.info.name, d) }
				}
			} else if name.hasSuffix(".tar") {
				tarData = data
			} else if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") || name.hasSuffix(".gz") {
				tarData = try GzipArchive.unarchive(archive: data)
			} else if name.hasSuffix(".tar.bz2") || name.hasSuffix(".tbz") || name.hasSuffix(".bz2") {
				tarData = try BZip2.decompress(data: data)
			} else if name.hasSuffix(".tar.xz") || name.hasSuffix(".txz") || name.hasSuffix(".xz") {
				tarData = try XZArchive.unarchive(archive: data)
			} else {
				// 不认识的后缀：依次尝试
				if let z = try? ZipContainer.open(container: data) {
					for e in z where e.info.type == .regular { if let d = e.data { write(e.info.name, d) } }
				} else if let s = try? SevenZipContainer.open(container: data) {
					for e in s where e.info.type == .regular { if let d = e.data { write(e.info.name, d) } }
				} else if let rar = try? Archive(fileURL: archive), let es = try? rar.entries() {
					for e in es where !e.directory { if let d = try? rar.extract(e) { write(e.fileName, d) } }
				} else {
					throw ExtractError.unsupported
				}
			}
			if let tarData {
				if let entries = try? TarContainer.open(container: tarData) {
					for e in entries where e.info.type == .regular { if let d = e.data { write(e.info.name, d) } }
				} else {
					// 单文件 gz/bz2/xz
					write(archive.deletingPathExtension().lastPathComponent, tarData)
				}
			}
		}
		
		var p12s: [URL] = [], provs: [URL] = [], txts: [URL] = []
		for (path, data) in files {
			let dest = out.appendingPathComponent(path)
			try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
			try data.write(to: dest)
			switch dest.pathExtension.lowercased() {
			case "p12", "pfx": p12s.append(dest)
			case "mobileprovision": provs.append(dest)
			case "txt": txts.append(dest)
			default: break
			}
		}
		
		var sets: [CertSet] = []
		for p12 in p12s {
			let dir = p12.deletingLastPathComponent()
			let prov = provs.first { $0.deletingLastPathComponent() == dir } ?? (provs.count == 1 ? provs[0] : nil)
			guard let prov else { continue }
			let txt = txts.first { $0.deletingLastPathComponent() == dir } ?? (txts.count == 1 ? txts[0] : nil)
			let folder = dir.path.replacingOccurrences(of: out.path, with: "")
			sets.append(.init(
				folder: folder.isEmpty ? p12.deletingPathExtension().lastPathComponent : folder.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
				p12: p12, provision: prov,
				password: txt.flatMap(passwordGuess(from:))
			))
		}
		if sets.isEmpty { throw ExtractError.notFound }
		return sets
	}
	
	/// 从 txt 里猜密码：优先 “密码:xxx / password:xxx”，否则取第一行非空文本
	static func passwordGuess(from url: URL) -> String? {
		guard let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))))) else { return nil }
		let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
		for l in lines {
			let lower = l.lowercased()
			if lower.contains("密码") || lower.contains("password") || lower.contains("pass") || lower.contains("pwd") {
				let parts = l.components(separatedBy: CharacterSet(charactersIn: ":：=　 "))
				if let v = parts.last?.trimmingCharacters(in: .whitespaces), !v.isEmpty, v.lowercased() != "password" { return v }
			}
		}
		return lines.count == 1 ? lines[0] : nil
	}
}

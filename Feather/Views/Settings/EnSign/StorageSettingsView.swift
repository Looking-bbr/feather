import SwiftUI

struct StorageSettingsView: View {
	@State private var _sizes: [String: String] = [:]
	
	private var _items: [(title: String, url: URL)] {
		[
			("文稿目录", URL.documentsDirectory),
			("存档", FileManager.default.archives),
			("证书", FileManager.default.certificates)
		]
	}
	
	var body: some View {
		Form {
			Section {
				ForEach(_items, id: \.title) { item in
					Button {
						if let u = item.url.toSharedDocumentsURL() { UIApplication.open(u) }
					} label: {
						HStack {
							Label(item.title, systemImage: "folder")
							Spacer()
							Text(_sizes[item.title] ?? "…").foregroundColor(.secondary)
						}
					}
				}
			} footer: {
				Text("点按可在“文件”App 中打开对应目录。")
			}
		}
		.navigationTitle("存储空间")
		.task {
			for item in _items {
				let size = Self.folderSize(item.url)
				_sizes[item.title] = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
			}
		}
	}
	
	static func folderSize(_ url: URL) -> Int64 {
		guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
		var total: Int64 = 0
		for case let f as URL in e {
			total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
		}
		return total
	}
}

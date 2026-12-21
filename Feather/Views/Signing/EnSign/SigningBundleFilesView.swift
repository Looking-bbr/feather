import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

/// 浏览 App 包内文件：标记删除、替换、添加。修改只在本次签名时应用，不改动原始导入包。
struct SigningBundleFilesView: View {
	let root: URL
	var relative: String = ""
	@Binding var options: Options
	
	@State private var _items: [URL] = []
	@State private var _replaceTarget: String?
	@State private var _isImporting = false
	
	private var _dir: URL { relative.isEmpty ? root : root.appendingPathComponent(relative) }
	
	private func _rel(_ url: URL) -> String {
		relative.isEmpty ? url.lastPathComponent : relative + "/" + url.lastPathComponent
	}
	
	var body: some View {
		List {
			let added = options.addFiles.keys.filter {
				($0 as NSString).deletingLastPathComponent == relative
			}.sorted()
			if !added.isEmpty {
				Section("待添加") {
					ForEach(added, id: \.self) { rel in
						Label((rel as NSString).lastPathComponent, systemImage: "plus.circle")
							.foregroundColor(.green)
							.swipeActions {
								Button("撤销", role: .destructive) { options.addFiles[rel] = nil }
							}
					}
				}
			}
			
			Section {
				ForEach(_items, id: \.path) { url in
					let rel = _rel(url)
					let removed = options.removeFiles.contains(rel)
					let replaced = options.replaceFiles[rel] != nil
					let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
					
					Group {
						if isDir && !removed {
							NavigationLink {
								SigningBundleFilesView(root: root, relative: rel, options: $options)
							} label: {
								_row(url.lastPathComponent, isDir: true, removed: removed, replaced: replaced)
							}
						} else {
							_row(url.lastPathComponent, isDir: isDir, removed: removed, replaced: replaced)
						}
					}
					.swipeActions(edge: .trailing) {
						if removed || replaced {
							Button("撤销") {
								options.removeFiles.removeAll { $0 == rel }
								options.replaceFiles[rel] = nil
							}
						} else {
							Button("删除", role: .destructive) { options.removeFiles.append(rel) }
							if !isDir {
								Button("替换") {
									_replaceTarget = rel
									_isImporting = true
								}
								.tint(.orange)
							}
						}
					}
				}
			} footer: {
				Text("左滑可删除或替换。修改只在本次签名时生效，不会改动原始安装包。")
			}
		}
		.navigationTitle(relative.isEmpty ? "App 包内文件" : (relative as NSString).lastPathComponent)
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				Button {
					_replaceTarget = nil
					_isImporting = true
				} label: {
					Image(systemName: "plus")
				}
			}
		}
		.sheet(isPresented: $_isImporting) {
			FileImporterRepresentableView(
				allowedContentTypes: [.item, .data, .content],
				onDocumentsPicked: { urls in
					_isImporting = false
					guard let picked = urls.first else { return }
					let stash = FileManager.default.temporaryDirectory
						.appendingPathComponent("EnSignBundleEdits", isDirectory: true)
						.appendingPathComponent(UUID().uuidString, isDirectory: true)
					try? FileManager.default.createDirectory(at: stash, withIntermediateDirectories: true)
					let copy = stash.appendingPathComponent(picked.lastPathComponent)
					guard (try? FileManager.default.copyItem(at: picked, to: copy)) != nil else { return }
					if let target = _replaceTarget {
						options.replaceFiles[target] = copy
					} else {
						let rel = relative.isEmpty ? picked.lastPathComponent : relative + "/" + picked.lastPathComponent
						options.addFiles[rel] = copy
					}
				}
			)
			.ignoresSafeArea()
		}
		.onAppear {
			_items = ((try? FileManager.default.contentsOfDirectory(
				at: _dir,
				includingPropertiesForKeys: [.isDirectoryKey],
				options: []
			)) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
		}
	}
	
	@ViewBuilder
	private func _row(_ name: String, isDir: Bool, removed: Bool, replaced: Bool) -> some View {
		HStack {
			Image(systemName: isDir ? "folder.fill" : "doc")
				.foregroundColor(isDir ? .accentColor : .secondary)
			Text(name)
				.strikethrough(removed)
				.foregroundColor(removed ? .red : .primary)
				.lineLimit(1)
			Spacer()
			if removed { Text("删除").font(.caption).foregroundColor(.red) }
			if replaced { Text("替换").font(.caption).foregroundColor(.orange) }
		}
	}
}

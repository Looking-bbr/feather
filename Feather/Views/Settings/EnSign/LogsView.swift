import SwiftUI
import NimbleExtensions

// MARK: - 运行日志：每次签名的完整日志
struct LogsView: View {
	struct Entry: Identifiable, Hashable {
		let url: URL
		var id: URL { url }
		var date: Date
		var success: Bool
		var appName: String
	}
	
	@State private var _entries: [Entry] = []
	@State private var _isClearPresenting = false
	
	var body: some View {
		List {
			if _entries.isEmpty {
				Text("暂无日志，签名后会在这里记录每次的完整过程。")
					.foregroundColor(.secondary)
			}
			ForEach(_entries) { entry in
				NavigationLink {
					LogDetailView(entry: entry)
				} label: {
					HStack(spacing: 12) {
						Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.circle.fill")
							.foregroundColor(entry.success ? .green : .red)
						VStack(alignment: .leading, spacing: 2) {
							Text(entry.appName).lineLimit(1)
							Text(entry.date.formatted(date: .abbreviated, time: .standard))
								.font(.footnote)
								.foregroundColor(.secondary)
						}
					}
				}
			}
			.onDelete { offsets in
				for i in offsets { try? FileManager.default.removeItem(at: _entries[i].url) }
				_entries.remove(atOffsets: offsets)
			}
		}
		.navigationTitle("运行日志")
		.toolbar {
			ToolbarItem(placement: .navigationBarTrailing) {
				Button("清空") { _isClearPresenting = true }
					.disabled(_entries.isEmpty)
			}
		}
		.confirmationDialog("清空全部运行日志？", isPresented: $_isClearPresenting, titleVisibility: .visible) {
			Button("清空", role: .destructive) {
				for e in _entries { try? FileManager.default.removeItem(at: e.url) }
				_entries = []
			}
			Button("取消", role: .cancel) {}
		}
		.onAppear(perform: _load)
		.refreshable { _load() }
	}
	
	private func _load() {
		let fm = FileManager.default
		let files = (try? fm.contentsOfDirectory(at: SignLog.logsDirectory, includingPropertiesForKeys: [.creationDateKey])) ?? []
		_entries = files
			.filter { $0.pathExtension == "log" }
			.map { url -> Entry in
				let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
				let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
				// 文件名：yyyyMMdd_HHmmss_成功/失败_应用名
				let success = parts.count > 2 ? parts[2] == "成功" : true
				let name = parts.count > 3 ? parts[3...].joined(separator: "_") : url.lastPathComponent
				return Entry(url: url, date: date, success: success, appName: name)
			}
			.sorted { $0.date > $1.date }
	}
}

struct LogDetailView: View {
	let entry: LogsView.Entry
	@State private var _text = ""
	
	var body: some View {
		ScrollView {
			Text(_text)
				.font(.system(.footnote, design: .monospaced))
				.textSelection(.enabled)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding()
		}
		.navigationTitle(entry.appName)
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .navigationBarTrailing) {
				Menu {
					Button {
						UIPasteboard.general.string = _text
					} label: {
						Label("复制", systemImage: "doc.on.doc")
					}
					Button {
						UIActivityViewController.show(activityItems: [entry.url])
					} label: {
						Label("分享", systemImage: "square.and.arrow.up")
					}
				} label: {
					Image(systemName: "ellipsis.circle")
				}
			}
		}
		.onAppear {
			_text = (try? String(contentsOf: entry.url, encoding: .utf8)) ?? ""
		}
	}
}

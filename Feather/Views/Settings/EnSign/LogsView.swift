import SwiftUI
import OSLog

struct LogsView: View {
	@State private var _lines: [String] = []
	@State private var _loading = true
	
	var body: some View {
		List {
			if _lines.isEmpty && !_loading {
				Text("暂无日志").foregroundColor(.secondary)
			}
			ForEach(Array(_lines.enumerated()), id: \.offset) { _, line in
				Text(line)
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
			}
		}
		.navigationTitle("运行日志")
		.overlay { if _loading { ProgressView() } }
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				Button {
					UIPasteboard.general.string = _lines.joined(separator: "\n")
				} label: {
					Image(systemName: "doc.on.doc")
				}
				.disabled(_lines.isEmpty)
			}
		}
		.task { await _load() }
		.refreshable { await _load() }
	}
	
	private func _load() async {
		_loading = true
		let result: [String] = await Task.detached { () -> [String] in
			guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return [] }
			let since = store.position(date: Date().addingTimeInterval(-3600))
			let df = DateFormatter()
			df.dateFormat = "HH:mm:ss"
			let subsystem = Bundle.main.bundleIdentifier ?? ""
			var out: [String] = []
			if let entries = try? store.getEntries(at: since) {
				for case let e as OSLogEntryLog in entries where e.subsystem == subsystem || e.subsystem.isEmpty {
					out.append("\(df.string(from: e.date)) [\(e.category)] \(e.composedMessage)")
				}
			}
			return Array(Array(out.suffix(500)).reversed())
		}.value
		_lines = result
		_loading = false
	}
}

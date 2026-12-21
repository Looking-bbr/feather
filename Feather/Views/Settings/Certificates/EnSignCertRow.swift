import SwiftUI
import Security

// MARK: - 证书行（易能签样式）
struct EnSignCertRow: View {
	@ObservedObject var cert: CertificatePair
	var selected: Bool = false
	@State private var _data: Certificate?
	@State private var _commonName: String?
	
	private var _days: Int {
		max(0, Calendar.current.dateComponents([.day], from: Date(), to: cert.expiration ?? Date()).day ?? 0)
	}
	
	private var _color: Color {
		if cert.revoked == true || (cert.expiration ?? .distantPast) <= Date() { return .red }
		if _days <= 30 { return .orange }
		return .green
	}
	
	private var _type: String {
		guard let d = _data else { return "" }
		// 企业描述文件带 ProvisionsAllDevices = true，且没有设备列表
		let isEnterprise = d.ProvisionsAllDevices == true || (d.ProvisionedDevices?.isEmpty ?? true)
		return isEnterprise ? "企业证书" : "个人证书"
	}
	
	private var _status: String? {
		if cert.revoked == true { return "已吊销" }
		if (cert.expiration ?? .distantPast) <= Date() { return "已过期" }
		return nil
	}
	
	var body: some View {
		HStack(spacing: 12) {
			Circle()
				.fill(_color)
				.frame(width: 10, height: 10)
			VStack(alignment: .leading, spacing: 4) {
				Text(cert.nickname ?? _commonName ?? _data?.Name ?? .localized("Unknown"))
					.font(.headline)
					.foregroundColor(.primary)
					.lineLimit(1)
				Text([_data?.TeamName, _type, _status ?? "\(_days)天"].compactMap { ($0?.isEmpty ?? true) ? nil : $0 }.joined(separator: " · "))
					.font(.subheadline)
					.foregroundColor(_status == nil ? .secondary : .red)
					.lineLimit(1)
			}
			Spacer(minLength: 0)
			if selected {
				Image(systemName: "checkmark.circle.fill")
					.font(.title2)
					.foregroundColor(.accentColor)
			}
		}
		.padding(.vertical, 4)
		.onAppear {
			let d = Storage.shared.getProvisionFileDecoded(for: cert)
			_data = d
			if
				let der = d?.DeveloperCertificates?.first,
				let sec = SecCertificateCreateWithData(nil, der as CFData),
				let summary = SecCertificateCopySubjectSummary(sec) as String?
			{
				_commonName = summary
			}
		}
	}
}

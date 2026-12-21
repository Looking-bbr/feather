import Foundation
import Zsign

extension Storage {
	enum RevocationResult { case good, revoked, unknown }
	
	/// 向苹果 OCSP 查询证书吊销状态，并更新本地标记（可恢复为未吊销）
	func checkRevocation(for cert: CertificatePair, completion: @escaping (RevocationResult) -> Void) {
		Zsign.checkRevokage(
			provisionPath: Storage.shared.getFile(.provision, from: cert)?.path ?? "",
			p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
			p12Password: cert.password ?? ""
		) { (status, _, _) in
			let result: RevocationResult
			if status == 1 { result = .revoked }
			else if status == 0 { result = .good }
			else { result = .unknown }
			DispatchQueue.main.async {
				if result == .revoked { cert.revoked = true }
				if result == .good { cert.revoked = false }
				self.saveContext()
				completion(result)
			}
		}
	}
}

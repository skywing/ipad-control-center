#if os(macOS)
  import CryptoKit
  import Foundation
  import Security

  // Store only the single public certificate in the endpoint's Keychain record.
  struct OMLXRoot {
    let der: Data
    let name: String
    let expires: Date
    var fingerprint: String {
      SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    init(_ input: Data, now: Date = Date()) throws {
      let invalid = Problem("Choose one public root CA certificate in PEM or DER format.")
      guard !input.isEmpty, input.count <= 65536 else { throw invalid }
      if let text = String(data: input, encoding: .utf8) {
        let lines = text.split(whereSeparator: { $0.isNewline })
          .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count >= 3, lines.first == "-----BEGIN CERTIFICATE-----",
          lines.last == "-----END CERTIFICATE-----",
          let decoded = Data(base64Encoded: lines.dropFirst().dropLast().joined())
        else { throw invalid }
        der = decoded
      } else {
        der = input
      }
      guard let cert = SecCertificateCreateWithData(nil, der as CFData),
        SecCertificateCopyData(cert) as Data == der,
        let subject = SecCertificateCopyNormalizedSubjectSequence(cert),
        let issuer = SecCertificateCopyNormalizedIssuerSequence(cert),
        CFEqual(subject, issuer),
        let values = SecCertificateCopyValues(
          cert,
          [
            kSecOIDBasicConstraints,
            kSecOIDX509V1ValidityNotBefore, kSecOIDX509V1ValidityNotAfter,
          ] as CFArray, nil)
          as? [String: Object]
      else { throw invalid }
      func value(_ oid: CFString) -> Any? { values[oid as String]?[kSecPropertyKeyValue as String] }
      guard let fields = value(kSecOIDBasicConstraints) as? [Object],
        fields.contains(where: {
          $0[kSecPropertyKeyLabel as String] as? String == "Certificate Authority"
            && $0[kSecPropertyKeyValue as String] as? String == "Yes"
        }),
        let start = value(kSecOIDX509V1ValidityNotBefore) as? TimeInterval,
        let end = value(kSecOIDX509V1ValidityNotAfter) as? TimeInterval
      else { throw invalid }
      expires = Date(timeIntervalSinceReferenceDate: end)
      guard now.timeIntervalSinceReferenceDate >= start, now < expires else {
        throw Problem("The root CA has expired or is not yet valid.")
      }
      name = SecCertificateCopySubjectSummary(cert) as String? ?? "Root CA"
    }
  }

  final class OMLXSessionDelegate: NSObject, URLSessionTaskDelegate {
    private let host: String
    private let port: Int
    private let root: SecCertificate?

    init(endpoint: OMLXEndpoint) throws {
      host = endpoint.base.host ?? ""
      port = endpoint.base.port ?? 443
      if let data = endpoint.rootDER {
        guard endpoint.isHTTPS, !host.isEmpty,
          let cert = SecCertificateCreateWithData(nil, try OMLXRoot(data).der as CFData)
        else { throw Problem("Invalid oMLX trust configuration.") }
        root = cert
      } else {
        root = nil
      }
    }

    func urlSession(
      _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
      completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
      guard let root else {
        completionHandler(.performDefaultHandling, nil)
        return
      }
      let space = challenge.protectionSpace
      guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
        space.host.caseInsensitiveCompare(host) == .orderedSame, space.port == port,
        let trust = space.serverTrust,
        SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString)) == errSecSuccess,
        SecTrustSetAnchorCertificates(trust, [root] as CFArray) == errSecSuccess,
        SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
        SecTrustEvaluateWithError(trust, nil)
      else {
        completionHandler(.cancelAuthenticationChallenge, nil)
        return
      }
      completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }
#endif

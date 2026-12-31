import SwiftUI
import UIKit

struct LaptopSource: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let headers: [String:String]
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct LaptopSaveView: View {
    let source: LaptopSource
    @Environment(\.dismiss) private var dismiss
    @State private var host = UserDefaults.standard.string(forKey: "sx.host") ?? ""
    @State private var key = ""
    @State private var status = ""
    @State private var busy = false
    @State private var job: String?
    @State private var finished = false
    @State private var monitor: Task<Void,Never>?

    private struct Reply: Decodable {
        let id: String?
        let message: String?
        let done: Bool?
    }

    var body: some View {
        VStack(spacing: 24) {
            Text(SXCopy.text("Save to laptop", "Guardar en el portátil")).font(.title).accessibilityAddTraits(.isHeader)
            Text(source.title).lineLimit(2)
            if job == nil && !busy {
                Text(SXCopy.text("Laptop HTTPS server, domain name only", "Servidor HTTPS del portátil, solo el nombre de dominio"))
                TextField(SXCopy.text("Laptop server", "Servidor del portátil"), text: $host)
                    .autocorrectionDisabled()
                SecureField(SXCopy.text("Receiver key", "Clave del receptor"), text: $key)
            }
            Text(status).lineLimit(3)
            if !finished && !busy {
                Button(job == nil ? SXCopy.text("Save entire file", "Guardar archivo completo") : SXCopy.text("Check progress", "Consultar progreso")) {
                    busy = true
                    monitor = Task { await save() }
                }
            }
            Button(job == nil ? SXCopy.text("Back", "Volver") : SXCopy.text("Return to video without stopping the save", "Volver al vídeo sin detener el guardado")) { dismiss() }
        }
        .frame(maxWidth: 1050)
        .onAppear {
            if let saved = UserDefaults.standard.string(forKey: "sx.host"), saved == host {
                key = Keychain.string("sx.receiver." + saved) ?? ""
            }
        }
        .onChange(of: host) { _ in key = "" }
        .onDisappear { monitor?.cancel() }
        .onExitCommand { dismiss() }
    }

    @MainActor private func announce(_ value: String) {
        status = value
        UIAccessibility.post(notification: .announcement, argument: value)
    }

    @MainActor private func save() async {
        defer { busy = false }
        let domain = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let secret = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard domain.contains("."), domain.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil,
              let base = URL(string: "https://\(domain)/sx-save"),
              secret.range(of: #"^[a-f0-9]{32}$"#, options: .regularExpression) != nil else {
            announce(SXCopy.text("Check the domain and 32-character key.", "Comprueba el dominio y la clave de 32 caracteres."))
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            while !Task.isCancelled {
                var request = URLRequest(url: job.map { base.appendingPathComponent($0) } ?? base)
                request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
                if job == nil {
                    status = SXCopy.text("Contacting laptop", "Contactando con el portátil")
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    let payload: [String:Any] = ["url":source.url.absoluteString,
                                                "title":source.title, "headers":source.headers]
                    request.httpBody = try JSONSerialization.data(withJSONObject: payload)
                }
                let (data, response) = try await session.data(for: request)
                switch (response as? HTTPURLResponse)?.statusCode {
                case 200, 202: break
                case 401: return announce(SXCopy.text("Incorrect key.", "Clave incorrecta."))
                case 409: return announce(SXCopy.text("A save is already in progress.", "Ya hay un guardado en curso."))
                case 400: return announce(SXCopy.text("Unsupported link or headers.", "Enlace o cabeceras no compatibles."))
                default: return announce(SXCopy.text("The receiver did not recognise the request.", "El receptor no reconoce la solicitud."))
                }
                let result = try JSONDecoder().decode(Reply.self, from: data)
                if job == nil, let id = result.id {
                    UserDefaults.standard.set(domain, forKey: "sx.host")
                    Keychain.set(secret, for: "sx.receiver." + domain)
                    job = id
                    announce(SXCopy.text("Request accepted. You can return to the video.", "Solicitud aceptada. Puedes volver al vídeo."))
                } else if let message = result.message, job != nil {
                    if result.done == true {
                        finished = true
                        return announce(message)
                    }
                    status = message
                } else { return announce(SXCopy.text("Invalid response from receiver.", "Respuesta del receptor no válida.")) }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            }
        } catch {
            if !Task.isCancelled { announce(SXCopy.text("Connection interrupted. Check the laptop before retrying.", "Conexión interrumpida. Comprueba el portátil antes de repetir.")) }
        }
    }
}

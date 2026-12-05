//
//  TokenRepository.swift
//  livery
//
//  Created by Nicolas Matias Garay on 18/12/2025.
//
import Foundation
import FirebaseAuth
import JWTDecode

/// Mantiene el JWT propio de la API (derivado del ID token de Firebase).
///
/// - Renueva de forma anticipada (antes de que venza).
/// - Serializa renovaciones concurrentes (una sola request en vuelo).
/// - Reintenta ante fallos transitorios de red.
/// - Descarta el token si cambió el usuario de Firebase.
final class TokenRepository {
    static let repository = TokenRepository()

    /// Se renueva si falta menos que esto para que venza.
    private static let margenRenovacion: TimeInterval = 5 * 60
    private static let maxIntentos = 3

    private let tokenService = TokenService()
    private let lock = NSLock()
    private var _accessToken: String?
    private var tokenUID: String?
    private var renovacionEnCurso: Task<String?, Never>?

    /// Último token conocido. Devuelve `nil` si está vencido, para que los llamadores
    /// nunca envíen un JWT muerto. `URLSession.authorizedData(for:)` renueva al vuelo.
    var accessToken: String? {
        lock.withLock {
            guard let token = _accessToken, isTokenActive(token: token) else { return nil }
            return token
        }
    }

    /// Compatibilidad con los ViewModels existentes: asegura que `accessToken` sea vigente.
    func validarToken(perfilUsuarioState: PerfilUsuarioState) async {
        _ = await obtenerTokenVigente()
    }

    /// Devuelve un token vigente, renovándolo si hace falta. `nil` si no hay sesión de Firebase
    /// o si no se pudo renovar (el token previo, si existe, sigue disponible en `accessToken`).
    func obtenerTokenVigente(forzar: Bool = false) async -> String? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }

        if !forzar, let token = tokenValido(para: uid) {
            return token
        }

        let tarea = tareaDeRenovacion()
        let resultado = await tarea.value
        lock.withLock { renovacionEnCurso = nil }
        return resultado
    }

    func limpiar() {
        lock.withLock {
            _accessToken = nil
            tokenUID = nil
        }
    }

    // MARK: - Privado

    private func tareaDeRenovacion() -> Task<String?, Never> {
        lock.withLock {
            if let existente = renovacionEnCurso { return existente }
            let nueva = Task<String?, Never> { [weak self] in
                await self?.renovar() ?? nil
            }
            renovacionEnCurso = nueva
            return nueva
        }
    }

    private func tokenValido(para uid: String) -> String? {
        lock.withLock {
            guard let token = _accessToken, tokenUID == uid,
                  isTokenActive(token: token, margen: Self.margenRenovacion) else { return nil }
            return token
        }
    }

    private func guardar(token: String, uid: String) {
        lock.withLock {
            _accessToken = token
            tokenUID = uid
        }
    }

    private func renovar() async -> String? {
        guard let user = Auth.auth().currentUser else { return nil }
        let uid = user.uid
        let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""

        for intento in 1...Self.maxIntentos {
            do {
                let firebaseIdToken = try await user.getIDToken()
                let respuesta = try await tokenService.solicitarToken(
                    request: FirebaseTokenRequest(firebaseIdToken: firebaseIdToken),
                    dispositivoID: dispositivoID
                )
                guardar(token: respuesta.accessToken, uid: uid)
                return respuesta.accessToken
            } catch {
                print("[Token] intento \(intento)/\(Self.maxIntentos) falló: \(error)")
                if intento < Self.maxIntentos {
                    try? await Task.sleep(nanoseconds: UInt64(intento) * 700_000_000)
                }
            }
        }
        return nil
    }
}

func isTokenActive(token: String?, margen: TimeInterval = 0) -> Bool {
    guard let token = token,
          let jwt = try? decode(jwt: token),
          let expiresAt = jwt.expiresAt else {
        return false
    }
    return expiresAt > Date().addingTimeInterval(margen)
}

// MARK: - URLSession con renovación automática de token

extension URLSession {
    /// Igual que `data(for:)`, pero para requests con `Authorization: Bearer`:
    /// usa siempre un token vigente y, si el servidor responde 401, renueva y reintenta una vez.
    func authorizedData(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer") == true else {
            return try await data(for: request)
        }

        var req = request
        if let token = await TokenRepository.repository.obtenerTokenVigente() {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await self.data(for: req)

        if (response as? HTTPURLResponse)?.statusCode == 401,
           let nuevo = await TokenRepository.repository.obtenerTokenVigente(forzar: true) {
            req.setValue("Bearer \(nuevo)", forHTTPHeaderField: "Authorization")
            return try await self.data(for: req)
        }

        return (data, response)
    }
}

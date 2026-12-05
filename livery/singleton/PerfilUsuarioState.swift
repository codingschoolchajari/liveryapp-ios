//
//  PerfilUsuarioState.swift
//  livery
//
//  Created by Nicolas Matias Garay on 18/12/2025.
//
import Foundation
import Combine
import FirebaseAuth
import FirebaseMessaging
import SwiftUI
import UIKit

@MainActor
class PerfilUsuarioState: ObservableObject {
    static let userDefaults = UserDefaults(suiteName: "group.livery.app")
    private static let usuarioCacheKey = "perfil_usuario_cache"
    private static let usuarioCacheEmailKey = "perfil_usuario_cache_email"
    
    @Published var currentUser: FirebaseAuth.User?
    @Published var usuario: Usuario? = nil
    @Published var configuracion: Configuracion?
    @Published var configuracionCargada: Bool = false
    @Published var sesionInicializada: Bool = false

    /// Fase de la sesión, derivada de Firebase. Es la fuente única de la navegación.
    enum SessionState: Equatable {
        case restoring   // decidiendo al arrancar
        case guest       // navegando sin cuenta (requisito de Apple)
        case signedIn    // sesión real
    }
    @Published private(set) var sessionState: SessionState = .restoring

    @Published var idDireccionSeleccionada: String? = nil
    @Published var ciudadSeleccionada: String? = nil
    @Published private(set) var direccionInvitado: UsuarioDireccion? = nil

    /// `true` cuando no hay sesión real: sin usuario o usuario anónimo de Firebase.
    var esInvitado: Bool { sessionState != .signedIn }
    var tieneSesionAutenticada: Bool { sessionState == .signedIn }

    var categoriaSeleccionadaHome: String? = nil

    /// Estado de la carga del perfil desde el backend.
    enum PerfilEstado: Equatable {
        case idle, cargando, listo, error
    }
    @Published private(set) var perfilEstado: PerfilEstado = .idle

    /// Email de la cuenta activa. Prioriza Firebase (fuente de verdad de la sesión)
    /// para no depender de que el perfil del backend haya cargado.
    var emailActual: String? {
        guard let user = Auth.auth().currentUser, !user.isAnonymous else { return nil }
        let email = (user.email ?? usuario?.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return email.isEmpty ? nil : email
    }
    
    private let configuracionesService = ConfiguracionesService()
    private let coberturasService = CoberturasService()
    private let usuariosService = UsuariosService()
    
    private var authListenerHandle: AuthStateDidChangeListenerHandle?
    private var cancellables = Set<AnyCancellable>()
    private var reintentoPerfilEnCurso = false

    init() {
        // Única fuente de verdad: Firebase. Un solo listener decide el estado de sesión
        // y dispara la carga del perfil (equivalente a onUserChanged en Android).
        authListenerHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                guard let self else { return }
                self.onUserChanged(user)
            }
        }
    }

    func inicializacion() async {
        sesionInicializada = false
        iniciarAlmacenamientoLocal()
        // Cargar primero la dirección persistida para que, al sincronizar usuario,
        // no se reemplace por la primera dirección disponible.
        await cargarDireccionSeleccionada()
        // El invitado siempre usa la dirección por defecto, sin importar lo persistido.
        if sessionState == .guest {
            configurarEstadoInvitado()
        }
        await buscarConfiguracion()
        
        // inicializacion() se llama también en cada login: suscribir una sola vez.
        if cancellables.isEmpty {
            Publishers.CombineLatest(
                $idDireccionSeleccionada,
                $usuario
            )
            .sink { [weak self] _, _ in
                guard let self else { return }

                Task {
                    await self.obtenerCiudadSeleccionada()
                }
            }
            .store(in: &cancellables)
        }

        sesionInicializada = true
    }

    // MARK: - Sesión reactiva

    /// Reacciona a cada cambio de usuario de Firebase.
    /// - Usuario real → carga el perfil (con reintentos y autorreparación).
    /// - Sin usuario real → modo invitado (dirección por defecto + token anónimo).
    private func onUserChanged(_ user: FirebaseAuth.User?) {
        if currentUser?.uid != user?.uid {
            TokenRepository.repository.limpiar()
        }
        currentUser = user

        if let user = user, !user.isAnonymous {
            sessionState = .signedIn
            usuario = nil
            limpiarEstadoInvitado()
            cargarUsuarioCacheSiCoincide(email: user.email)
            Task { await cargarPerfilConReintentos() }
        } else {
            sessionState = .guest
            usuario = nil
            perfilEstado = .idle
            limpiarUsuarioCache()
            configurarEstadoInvitado()
            Task { await asegurarSesionInvitadaLista() }
        }
    }

    /// Asegura que, en modo invitado, exista una sesión anónima para obtener el token
    /// del backend. Idempotente; lo llama el listener y el splash antes de navegar.
    func asegurarSesionInvitadaLista() async {
        guard sessionState == .guest else { return }
        if Auth.auth().currentUser == nil {
            do {
                _ = try await Auth.auth().signInAnonymously()
                print("[Invitado] Sesión anónima iniciada")
            } catch {
                print("[Invitado] Error iniciando sesión anónima: \(error.localizedDescription)")
            }
        }
    }

    private func cargarPerfilConReintentos() async {
        await buscarUsuario()
        if perfilEstado == .error {
            await reintentarCargaPerfil()
        }
    }
    
    func iniciarAlmacenamientoLocal(){
        let key = ConfiguracionesUtil.ID_DISPOSITIVO_KEY
        
        if let dispositivoID = UserDefaults.standard.object(forKey: key) {
            print("DispositivoID encontrado: \(dispositivoID)")
        } else {
            let nuevoDispositivoID = UUID().uuidString.lowercased()
            
            UserDefaults.standard.set(nuevoDispositivoID, forKey: key)
            print("Nuevo DispositivoID: \(nuevoDispositivoID)")
        }
    }
    
    /// Carga el perfil desde el backend. Si el usuario no existe en el backend (404),
    /// lo crea (PUT /actualizar) y vuelve a pedirlo: repara cuentas que existen en
    /// Firebase pero quedaron sin documento en la base.
    func buscarUsuario() async {
        guard let email = emailActual else { return }
        if usuario == nil { perfilEstado = .cargando }

        do {
            do {
                self.usuario = try await traerUsuario(email: email)
            } catch UsuariosServiceError.usuarioNoEncontrado {
                print("[Perfil] Usuario inexistente en backend, creándolo...")
                guard await actualizarUsuario() else { throw UsuariosServiceError.usuarioNoEncontrado }
                self.usuario = try await traerUsuario(email: email)
            }

            perfilEstado = .listo
            limpiarEstadoInvitado()
            guardarUsuarioCache()

            // Si el ID guardado no existe en las direcciones actuales,
            // dejamos la selección en nil para que la UI muestre "Seleccionar dirección".
            let idsDirecciones = Set((usuario?.direcciones ?? []).map { $0.id })
            if let idSeleccionado = idDireccionSeleccionada,
               !idsDirecciones.contains(idSeleccionado) {
                idDireccionSeleccionada = nil
                UserDefaults.standard.removeObject(forKey: ConfiguracionesUtil.ID_DIRECCION_KEY)
            }
        } catch {
            print("Error al buscar usuario: \(error)")
            // No marcar error si ya tenemos datos: un refresco en segundo plano
            // que falla no debe mostrar el banner de "no pudimos cargar tu cuenta".
            if usuario == nil {
                perfilEstado = .error
                cargarUsuarioCacheSiCoincide(email: email)
            }
        }
    }

    private func traerUsuario(email: String) async throws -> Usuario {
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
        return try await usuariosService.buscarUsuario(
            token: accessToken,
            dispositivoID: dispositivoID,
            email: email
        )
    }

    /// Reintenta cargar el perfil con backoff (2s, 4s, 8s). Seguro de llamar varias veces.
    func reintentarCargaPerfil() async {
        guard tieneSesionAutenticada, !reintentoPerfilEnCurso else { return }
        reintentoPerfilEnCurso = true
        defer { reintentoPerfilEnCurso = false }

        for espera in [2, 4, 8] {
            try? await Task.sleep(nanoseconds: UInt64(espera) * 1_000_000_000)
            guard tieneSesionAutenticada else { return }
            await buscarUsuario()
            if perfilEstado == .listo { return }
        }
    }

    /// Garantiza que el usuario exista en el backend antes de operar sobre él
    /// (p. ej. guardar una dirección). Repara cuentas sin documento.
    func asegurarPerfil() async {
        guard tieneSesionAutenticada else { return }
        if usuario == nil || perfilEstado != .listo {
            await buscarUsuario()
        }
    }

    /// Para llamar al volver la app a primer plano o desde un botón "Reintentar".
    func recargarPerfilSiHaceFalta() async {
        guard tieneSesionAutenticada else { return }
        if usuario == nil || perfilEstado == .error {
            await buscarUsuario()
        }
    }
    
    @discardableResult
    func actualizarUsuario() async -> Bool {
        guard let email = emailActual else { return false }
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        do{
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            let usuarioActualizado = Usuario (
                email: email,
                nombre: currentUser?.displayName ?? ""
            )
            
            try await usuariosService.actualizarUsuario(
                token: accessToken,
                dispositivoID: dispositivoID,
                usuario: usuarioActualizado
            )
            return true
        }
        catch {
            print("Error al actualizar usuario: \(error)")
            return false
        }
    }
    
    func actualizarDatosPersonales(nombre: String, apellido: String) async {
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        do {
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            let datosPersonales = UsuarioDatosPersonales(
                nombre: nombre,
                apellido: apellido
            )

            guard let email = emailActual else {
                print("No hay sesión de usuario activa")
                return
            }

            try await usuariosService.actualizarDatosPersonales(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                datosPersonales: datosPersonales
            )
            
        } catch {
            print("Error al actualizar Datos Personales: \(error.localizedDescription)")
        }
    }

    func actualizarDni(dni: String) async -> Bool {
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""

        do {
            guard let email = emailActual, !email.isEmpty else {
                return false
            }

            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            try await usuariosService.actualizarDni(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                dni: dni
            )

            await buscarUsuario()
            return true
        } catch {
            print("Error al actualizar DNI: \(error.localizedDescription)")
            return false
        }
    }
    
    func obtenerFirebaseIdToken() async -> String? {
        do {
            // Esperamos a que Firebase nos dé el token
            if let token = try await Auth.auth().currentUser?.getIDToken() {
                return token
            }
        } catch {
            print("❌ Error obteniendo el token: \(error.localizedDescription)")
        }
        return nil
    }
    
    // Configuracion
    func buscarConfiguracion() async {
        self.configuracionCargada = false
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        do {
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            self.configuracion = try await configuracionesService.buscar(
                token: accessToken,
                dispositivoID: dispositivoID
            )
            self.configuracionCargada = true
        } catch {
            self.configuracion = nil
            print("Error al buscar configuracion: \(error)")
            self.configuracionCargada = false
        }
    }
    
    // Direccion
    func obtenerDireccionSeleccionada() -> String {
        let direccion = direccionesDisponibles()
            .first { $0.id == idDireccionSeleccionada }
        
        return direccion.map {
            StringUtils.formatearDireccion($0.calle, $0.numero, $0.departamento)
        } ?? ""
    }
    
    func actualizarDireccionSeleccionada(idDireccion: String) async {
        self.idDireccionSeleccionada = idDireccion
        
        UserDefaults.standard.set(
            idDireccion,
            forKey: ConfiguracionesUtil.ID_DIRECCION_KEY
        )
    }
    
    func cargarDireccionSeleccionada() async {
        let direccionGuardada = UserDefaults.standard.string(
            forKey: ConfiguracionesUtil.ID_DIRECCION_KEY
        )

        if let direccionGuardada, !direccionGuardada.isEmpty {
            self.idDireccionSeleccionada = direccionGuardada
        } else {
            self.idDireccionSeleccionada = nil
        }
    }
    
    func obtenerUsuarioDireccion() -> UsuarioDireccion? {
        return direccionesDisponibles().first {
            $0.id == idDireccionSeleccionada
        }
    }

    func direccionesDisponibles() -> [UsuarioDireccion] {
        if esInvitado {
            return direccionInvitado.map { [$0] } ?? []
        }

        return usuario?.direcciones ?? []
    }

    func nombreVisiblePerfil() -> String {
        if esInvitado {
            return "Invitado"
        }

        let nombreCompleto = usuario?.obtenerNombreCompleto().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !nombreCompleto.isEmpty {
            return nombreCompleto
        }

        let nombreUsuario = usuario?.nombre.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !nombreUsuario.isEmpty {
            return nombreUsuario
        }

        let nombreFirebase = currentUser?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !nombreFirebase.isEmpty {
            return nombreFirebase
        }

        let email = emailVisiblePerfil()
        if !email.isEmpty, let localPart = email.split(separator: "@").first {
            return String(localPart)
        }

        return "Tu cuenta"
    }

    func emailVisiblePerfil() -> String {
        let emailUsuario = usuario?.email.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !emailUsuario.isEmpty {
            return emailUsuario
        }

        return currentUser?.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func obtenerCiudadSeleccionada() async {
        // El usuario invitado ya tiene la ciudad hardcodeada; no llamar a la API sin token.
        guard !esInvitado else { return }
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        do {
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            let usuarioDireccion = obtenerUsuarioDireccion()
            
            if let usuarioDireccion {
                let point = usuarioDireccion.coordenadas
                
                let ciudadResponse : CiudadResponse = try await coberturasService.buscarCiudadPorUbicacion(
                    token: accessToken,
                    dispositivoID: dispositivoID,
                    latitud: point.coordinates[0],
                    longitud: point.coordinates[1]
                )
                if ciudadResponse.ciudad.isEmpty {
                    self.ciudadSeleccionada = StringUtils.sinCobertura
                } else {
                    self.ciudadSeleccionada = ciudadResponse.ciudad
                }
            }
        } catch {
            print("Error al obtener ciudad seleccionada: \(error)")
        }
    }
    
    // MARK: - Usuario Invitado (modo sin sesión)

    /// Prepara el contexto de invitado: dirección por defecto y ciudad fija.
    /// La sesión anónima (para el token) se asegura en `asegurarSesionInvitadaLista`.
    private func configurarEstadoInvitado() {
        let direccionDefault = GuestContext.direccionPorDefecto
        self.usuario = nil
        self.direccionInvitado = direccionDefault
        self.idDireccionSeleccionada = direccionDefault.id
        self.ciudadSeleccionada = GuestContext.ciudad
        print("[Invitado] Estado seteado. uid=\(String(describing: self.currentUser?.uid)), ciudad=\(self.ciudadSeleccionada ?? "nil")")
    }

    func eliminarDireccion(idDireccion: String) async {
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
    
        guard let email = emailActual, !email.isEmpty else {
            return
        }

        do {
            // 3. Llamada al repositorio/servicio (Equivalente a usuariosRepository)
            // Usamos 'try await' para el concepto de 'suspend'
            try await usuariosService.eliminarDireccion(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                idDireccion: idDireccion
            )
            
            await buscarUsuario()

            if self.idDireccionSeleccionada == idDireccion {
                let nuevaDireccionID = direccionesDisponibles().first?.id ?? ""
                
                self.idDireccionSeleccionada = nuevaDireccionID
                UserDefaults.standard.set(nuevaDireccionID, forKey: ConfiguracionesUtil.ID_DIRECCION_KEY)
            }
            
        } catch {
            print("Error al eliminar dirección: \(error)")
        }
    }
    
    // Favoritos
    
    func agregarFavorito(
            idFavorito: String,
            idComercio: String,
            nombreComercio: String,
            logoComercioURL: String,
            idProducto: String?,
            idPromocion: String?,
            nombre: String,
            imagenURL: String?
    ) async {
        guard let email = emailActual, !email.isEmpty else { return }
        
        // 1. CREAR EL OBJETO
        let nuevoFavorito = UsuarioFavorito(
            id: idFavorito,
            idComercio: idComercio,
            nombreComercio: nombreComercio,
            logoComercioURL: logoComercioURL,
            idProducto: idProducto,
            idPromocion: idPromocion,
            nombre: nombre,
            imagenURL: imagenURL
        )

        // 2. ACTUALIZACIÓN OPTIMISTA: Modificar localmente antes de la red
        let copiaUsuarioPrevio = self.usuario // Guardamos copia por si hay que revertir
        if var favoritos = self.usuario?.favoritos {
            favoritos.append(nuevoFavorito)
            self.usuario?.favoritos = favoritos // Reasignamos el array modificado
        }

        do {
            await TokenRepository.repository.validarToken(perfilUsuarioState: self)
            let accessToken = TokenRepository.repository.accessToken ?? ""
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            try await usuariosService.agregarFavorito(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                usuarioFavorito: nuevoFavorito
            )
            
            // 3. Sincronizar con el servidor para asegurar consistencia
            await buscarUsuario()
            
        } catch {
            // 4. REVERTIR si falla
            self.usuario = copiaUsuarioPrevio
            print("Error al agregar favorito: \(error.localizedDescription)")
        }
    }

    func eliminarFavorito(idFavorito: String?) async {
        guard let email = emailActual, !email.isEmpty, let id = idFavorito else { return }
        
        // 1. ACTUALIZACIÓN OPTIMISTA
        let copiaUsuarioPrevio = self.usuario
        if var favoritos = self.usuario?.favoritos {
            favoritos.removeAll(where: { $0.id == id })
            self.usuario?.favoritos = favoritos // Reasignamos el array modificado
        }

        do {
            await TokenRepository.repository.validarToken(perfilUsuarioState: self)
            let accessToken = TokenRepository.repository.accessToken ?? ""
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            try await usuariosService.eliminarFavorito(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                idFavorito: id
            )
            
            await buscarUsuario()
            
        } catch {
            // REVERTIR si falla el borrado en el servidor
            self.usuario = copiaUsuarioPrevio
            print("Error al eliminar favorito: \(error.localizedDescription)")
        }
    }
    
    // Notificaciones
    func generarTokenFCM() async {
        do {
            await TokenRepository.repository.validarToken(perfilUsuarioState: self)
            let accessToken = TokenRepository.repository.accessToken ?? ""
            
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            // 1. Obtener el token de FCM (Equivalente a .token.await())
            let tokenFCM = try await Messaging.messaging().token()
            
            // 3. Obtener el email del usuario (Asumiendo que usas Firebase Auth)
            let email = emailActual ?? ""
            
            // 4. Llamar a tu repositorio para actualizar en el backend
            // Nota: Asegúrate de que tu función en el repo sea 'async'
            try await usuariosService.actualizarTokenFCM(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email,
                tokenFCM: tokenFCM
            )
            
            print("✅ Token FCM actualizado con éxito: \(tokenFCM)")
            
        } catch {
            print("❌ El tokenFCM no ha podido ser generado o enviado: \(error.localizedDescription)")
        }
    }
    
    // Premios
    func restarGirosRuleta() {
        // Si 'usuario' es @Published, esto notificará automáticamente a la UI
        if var u = usuario, let giros = u.premios?.girosRestantes {
            u.premios?.girosRestantes = max(0, giros - 1)
            self.usuario = u
        }
    }
    
    // Eliminación de usuario
    func eliminarUsuario() async {
        await TokenRepository.repository.validarToken(perfilUsuarioState: self)
        let accessToken = TokenRepository.repository.accessToken ?? ""
        
        guard let email = emailActual, !email.isEmpty else {
            return
        }
        
        do {
            let dispositivoID = UserDefaults.standard.string(forKey: ConfiguracionesUtil.ID_DISPOSITIVO_KEY) ?? ""
            
            try await usuariosService.eliminarUsuario(
                token: accessToken,
                dispositivoID: dispositivoID,
                email: email
            )
            
            // Cerrar sesión en Firebase: el listener limpia el estado y pasa a invitado.
            try? Auth.auth().signOut()
            
        } catch {
            print("❌ Error al eliminar el usuario: \(error.localizedDescription)")
        }
    }

    private func guardarUsuarioCache() {
        guard let usuario,
              let email = emailActual,
              !email.isEmpty,
              let data = try? JSONEncoder().encode(usuario) else {
            return
        }

        UserDefaults.standard.set(data, forKey: Self.usuarioCacheKey)
        UserDefaults.standard.set(email.lowercased(), forKey: Self.usuarioCacheEmailKey)
    }

    private func cargarUsuarioCacheSiCoincide(email: String?) {
        guard let email = email?.lowercased(),
              let emailCacheado = UserDefaults.standard.string(forKey: Self.usuarioCacheEmailKey)?.lowercased(),
              email == emailCacheado,
              let data = UserDefaults.standard.data(forKey: Self.usuarioCacheKey),
              let usuarioCacheado = try? JSONDecoder().decode(Usuario.self, from: data) else {
            return
        }

        self.usuario = usuarioCacheado
    }

    private func limpiarUsuarioCache() {
        UserDefaults.standard.removeObject(forKey: Self.usuarioCacheKey)
        UserDefaults.standard.removeObject(forKey: Self.usuarioCacheEmailKey)
    }

    private func limpiarEstadoInvitado() {
        direccionInvitado = nil
    }
}


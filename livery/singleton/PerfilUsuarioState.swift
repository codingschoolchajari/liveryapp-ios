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
    
    @Published var idDireccionSeleccionada: String? = nil
    @Published var ciudadSeleccionada: String? = nil
    @Published private(set) var direccionInvitado: UsuarioDireccion? = nil

    /// `true` cuando no hay sesión real: sin usuario o usuario anónimo de Firebase.
    var esInvitado: Bool { currentUser?.isAnonymous ?? true }
    var tieneSesionAutenticada: Bool { currentUser != nil && !esInvitado }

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
        // Única fuente de verdad: Firebase. Mantiene `currentUser` siempre sincronizado.
        authListenerHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                guard let self else { return }
                if self.currentUser?.uid != user?.uid {
                    TokenRepository.repository.limpiar()
                }
                self.currentUser = user
            }
        }
    }

    func inicializacion() async {
        sesionInicializada = false
        iniciarAlmacenamientoLocal()
        // Cargar primero la dirección persistida para que, al sincronizar usuario,
        // no se reemplace por la primera dirección disponible.
        await cargarDireccionSeleccionada()
        await validarYSincronizarSesion()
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
    
    func validarYSincronizarSesion() async {
        // Capturamos el usuario de Firebase
        let firebaseUser = Auth.auth().currentUser
        self.currentUser = firebaseUser
        
        if let user = firebaseUser {
            // Los usuarios anónimos solo necesitan el token para la API;
            // no tienen perfil en el backend, así que no buscamos usuario.
            guard !user.isAnonymous else {
                self.usuario = nil
                cargarEstadoInvitadoSiCorresponde()
                return
            }

            limpiarEstadoInvitado()
            cargarUsuarioCacheSiCoincide(email: user.email)

            // El token propio se renueva dentro de TokenRepository; un error de red
            // nunca desloguea. Si falla, se reintenta en segundo plano.
            await buscarUsuario()
            if perfilEstado == .error {
                Task { await reintentarCargaPerfil() }
            }
        } else {
            // No hay usuario en Firebase
            self.usuario = nil
            limpiarEstadoInvitado()
            limpiarUsuarioCache()
            // Evita estado mixto: logueado=true con sesión real inexistente.
            UserDefaults.standard.set(false, forKey: "logueado")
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
            perfilEstado = .error
            if usuario == nil {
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

    /// Configura el contexto de navegación de invitado con dirección por defecto
    /// y sesión anónima de Firebase para obtener token de backend.
    func configurarUsuarioInvitado() async {
        // 1. Primero completar el sign-in anónimo para que el token esté listo
        //    antes de que los observers disparen la carga de datos.
        if Auth.auth().currentUser == nil {
            do {
                let result = try await Auth.auth().signInAnonymously()
                self.currentUser = result.user
                print("[Invitado] Sesión anónima iniciada: \(result.user.uid)")
            } catch {
                print("[Invitado] Error iniciando sesión anónima: \(error.localizedDescription)")
            }
        } else if let existing = Auth.auth().currentUser, existing.isAnonymous {
            self.currentUser = existing
            print("[Invitado] Reutilizando sesión anónima existente: \(existing.uid)")
        } else if let existing = Auth.auth().currentUser {
            print("[Invitado] currentUser existente NO es anónimo: \(existing.uid), isAnonymous=\(existing.isAnonymous)")
        }

        // 2. Solo después asignar el estado de invitado — así cuando HomeViewModel observe
        //    ciudadSeleccionada, el token ya está disponible.
        let idDireccionDefault = "_invitado_default_"
        let coordenadasChajari = Point(coordinates: [-30.758463452217256, -57.98012148325772])
        let direccionDefault = UsuarioDireccion(
            id: idDireccionDefault,
            calle: "Sarmiento",
            numero: "2710",
            departamento: "",
            indicaciones: "Dirección por defecto",
            coordenadas: coordenadasChajari
        )
        self.usuario = nil
        self.direccionInvitado = direccionDefault
        self.idDireccionSeleccionada = idDireccionDefault
        self.ciudadSeleccionada = "chajari_entre-rios"
        print("[Invitado] Estado seteado. currentUser=\(String(describing: self.currentUser?.uid)), ciudad=\(self.ciudadSeleccionada ?? "nil")")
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
            
            // Forzar flujo de app a autenticación en RootContainerView
            UserDefaults.standard.set(false, forKey: "logueado")
            
            // Limpiar datos locales
            self.usuario = nil
            self.currentUser = nil
            limpiarEstadoInvitado()
            limpiarUsuarioCache()
            
            // Cerrar sesión en Firebase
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

    private func cargarEstadoInvitadoSiCorresponde() {
        if direccionInvitado == nil {
            let idDireccionDefault = "_invitado_default_"
            let coordenadasChajari = Point(coordinates: [-30.758463452217256, -57.98012148325772])
            direccionInvitado = UsuarioDireccion(
                id: idDireccionDefault,
                calle: "Sarmiento",
                numero: "2710",
                departamento: "",
                indicaciones: "Dirección por defecto",
                coordenadas: coordenadasChajari
            )
        }

        if idDireccionSeleccionada == nil {
            idDireccionSeleccionada = direccionInvitado?.id
        }

        if ciudadSeleccionada == nil || ciudadSeleccionada?.isEmpty == true {
            ciudadSeleccionada = "chajari_entre-rios"
        }
    }
}


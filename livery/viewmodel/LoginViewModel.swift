//
//  LoginViewModel.swift
//  livery
//
//  Created by Nicolas Matias Garay on 18/12/2025.
//
import Foundation
import SwiftUI
import AuthenticationServices
import FirebaseAuth

@MainActor
class LoginViewModel: ObservableObject {
    
    func handleAuthorization(
        _ authorization: ASAuthorization,
        _ perfilUsuarioState: PerfilUsuarioState,
        _ currentNonce: String?
    ) {
        if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
            let nombreApple = (appleIDCredential.fullName?.givenName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let apellidoApple = (appleIDCredential.fullName?.familyName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let nonce = currentNonce else {
                fatalError("Invalid state: A login callback was received, but no login request was sent.")
            }

            guard let identityToken = appleIDCredential.identityToken else {
                print("No se pudo obtener el token de identidad")
                return
            }

            guard let tokenString = String(data: identityToken, encoding: .utf8) else {
                print("No se pudo convertir el token de identidad a string")
                return
            }

            let credential = OAuthProvider.appleCredential(
                withIDToken: tokenString,
                rawNonce: nonce,
                fullName: appleIDCredential.fullName
            )

            Auth.auth().signIn(with: credential) { authResult, error in
                if let error = error {
                    print("Error: \(error.localizedDescription)")
                    return
                }

                Task {
                    // La sesión la maneja el listener de Firebase (onUserChanged).
                    // Aquí solo preparamos el estado y sincronizamos el perfil.
                    await perfilUsuarioState.inicializacion()
                    await perfilUsuarioState.actualizarUsuario()
                    await perfilUsuarioState.generarTokenFCM()

                    let formularioHabilitado = perfilUsuarioState
                        .configuracion?
                        .configuracionIOS
                        .formularioDatosPersonalesHabilitado

                    if formularioHabilitado == false {
                        await self.cargarDatosPersonalesDesdeAppleSiCorresponde(
                            perfilUsuarioState: perfilUsuarioState,
                            nombreApple: nombreApple,
                            apellidoApple: apellidoApple
                        )
                    }
                }
            }
        }
    }

    private func cargarDatosPersonalesDesdeAppleSiCorresponde(
        perfilUsuarioState: PerfilUsuarioState,
        nombreApple: String,
        apellidoApple: String
    ) async {
        let nombreActual = perfilUsuarioState.usuario?
            .datosPersonales?
            .nombre
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let apellidoActual = perfilUsuarioState.usuario?
            .datosPersonales?
            .apellido
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let nombreFinal = nombreActual.isEmpty ? nombreApple : nombreActual
        let apellidoFinal = apellidoActual.isEmpty ? apellidoApple : apellidoActual

        guard !nombreFinal.isEmpty, !apellidoFinal.isEmpty else {
            return
        }

        if nombreFinal == nombreActual, apellidoFinal == apellidoActual {
            return
        }

        await perfilUsuarioState.actualizarDatosPersonales(
            nombre: nombreFinal,
            apellido: apellidoFinal
        )

        await perfilUsuarioState.buscarUsuario()
    }
    
    // Método para desloguearse
    func signOut(
        navManager: NavigationManager,
        carritoViewModel: CarritoViewModel
    ) {
        do {
            try Auth.auth().signOut()
            carritoViewModel.limpiarCarrito()
            // El listener de Firebase pasa a modo invitado y limpia el estado.
            // RootContainerView navega según sessionState.
            navManager.select(.home)
            navManager.replaceRoot(with: .main)
            print("Usuario deslogueado y estado limpiado")
        } catch let error as NSError {
            print("Error al desloguear: \(error)")
        }
    }
}

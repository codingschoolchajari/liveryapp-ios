//
//  SplashScreenView.swift
//  livery
//
//  Created by Nicolas Matias Garay on 17/12/2025.
//
import SwiftUI

struct SplashScreenView: View {
    @EnvironmentObject var perfilUsuarioState: PerfilUsuarioState
    @EnvironmentObject var carritoViewModel: CarritoViewModel
    
    var body: some View {
        LottieView(animationName: "splash_screen", endFrame: 171) {
            Task {
                // 1. Ejecutamos TODA la inicialización
                await perfilUsuarioState.inicializacion()

                // 2. Garantizamos el token de invitado (sesión anónima) si corresponde.
                await perfilUsuarioState.asegurarSesionInvitadaLista()
                carritoViewModel.limpiarCarrito()

                // 3. Si hay sesión real, refrescamos el token FCM.
                if perfilUsuarioState.tieneSesionAutenticada {
                    await perfilUsuarioState.generarTokenFCM()
                }

                // La navegación la decide RootContainerView según `sessionState`.
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

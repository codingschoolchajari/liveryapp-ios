//
//  GuestContext.swift
//  livery
//
//  Created by Nicolas Matias Garay.
//
import Foundation

/// Valores por defecto del modo invitado (navegación sin cuenta, requisito de Apple).
/// Centralizados para evitar duplicación entre `configurarEstadoInvitado` y la caché.
enum GuestContext {
    static let ciudad = "chajari_entre-rios"
    static let idDireccionDefault = "_invitado_default_"
    static let coordenadas = Point(coordinates: [-30.758463452217256, -57.98012148325772])

    static var direccionPorDefecto: UsuarioDireccion {
        UsuarioDireccion(
            id: idDireccionDefault,
            calle: "Sarmiento",
            numero: "2710",
            departamento: "",
            indicaciones: "Dirección por defecto",
            coordenadas: coordenadas
        )
    }
}

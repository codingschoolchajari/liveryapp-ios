//
//  ConfiguracionesUtil.swift
//  livery
//
//  Created by Nicolas Matias Garay on 18/12/2025.
//
struct ConfiguracionesUtil {
    
    static let ID_DISPOSITIVO_KEY = "idDispositivo"
    
    static let ID_DIRECCION_KEY = "idDireccionSeleccionada"

    // ⚠️ TEST: forzar el formulario de complejo termal sin depender del GPS.
    // Poner en false (o borrar) para producción.
    static let forzarFormularioComplejoTermal = true
    static let localidadComplejoTermalTest = "chajari_entre-rios"
    static let coordenadasComplejoTermalTest = (lat: -30.74197473313755, lng: -58.01297826011577)
    
}

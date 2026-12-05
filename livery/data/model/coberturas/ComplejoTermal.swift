//
//  ComplejoTermal.swift
//  livery
//
import Foundation

struct ComplejoTermal: Codable, Equatable, Identifiable {
    let nombre: String
    let localidad: String?
    let coordenadas: Point

    var id: String { nombre }
}

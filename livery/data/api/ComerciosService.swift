//
//  ComerciosService.swift
//  livery
//
//  Created by Nicolas Matias Garay on 16/12/2025.
//
import Foundation

class ComerciosService {
    
    func buscarComercio(
        token: String,
        dispositivoID: String, 
        idInterno: String,
        datosPrincipales: Bool = false
    ) async throws -> Comercio {

        guard var components = URLComponents(string: "\(comerciosURL)/buscar/\(idInterno)") else { throw URLError(.badURL) }

        components.queryItems = [
            URLQueryItem(name: "datosPrincipales", value: String(datosPrincipales))
        ]

        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")

        let (data, _) = try await URLSession.shared.authorizedData(for: request)
        return try JSONDecoder().decode(Comercio.self, from: data)
    }

    func buscarComercioPorProducto(
        token: String,
        dispositivoID: String,
        idInterno: String,
        idProducto: String
    ) async throws -> Comercio {
        
        guard let url = URL(string: "\(comerciosURL)/buscarComercioPorProducto/\(idInterno)/\(idProducto)") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")

        let (data, response) = try await URLSession.shared.authorizedData(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200...299 ~= httpResponse.statusCode else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(Comercio.self, from: data)
    }

    func buscarPorCategoria(
        token: String,
        dispositivoID: String, 
        localidad: String,
        categoria: String,
        skip: Int,
        limit: Int,
        latitudUsuario: Double? = nil,
        longitudUsuario: Double? = nil
    ) async throws -> [Comercio] {

        guard var components = URLComponents(string: "\(comerciosURL)/buscarPorCategoria/\(categoria)") else { throw URLError(.badURL) }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "skip", value: String(skip)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let lat = latitudUsuario {
            queryItems.append(URLQueryItem(name: "latitudUsuario", value: String(lat)))
        }
        if let lon = longitudUsuario {
            queryItems.append(URLQueryItem(name: "longitudUsuario", value: String(lon)))
        }
        components.queryItems = queryItems

        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")
        request.setValue(localidad, forHTTPHeaderField: "localidad")

        let (data, _) = try await URLSession.shared.authorizedData(for: request)
        return try JSONDecoder().decode([Comercio].self, from: data)
    }

    func buscarComercioEnvios(
        token: String,
        dispositivoID: String,
        idInterno: String
    ) async throws -> ComercioEnvios {
        
        guard let url = URL(string: "\(comerciosURL)/buscarComercioEnvios/\(idInterno)") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")

        let (data, response) = try await URLSession.shared.authorizedData(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200...299 ~= httpResponse.statusCode else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(ComercioEnvios.self, from: data)
    }
    
    func buscarDescuentos(
        token: String,
        dispositivoID: String,
        localidad: String,
        skip: Int,
        limit: Int,
        latitudUsuario: Double,
        longitudUsuario: Double
    ) async throws -> [ComercioDescuentos] {
        
        guard var components = URLComponents(string: "\(comerciosURL)/buscarDescuentosPorDistancia") else { throw URLError(.badURL) }

        components.queryItems = [
            URLQueryItem(name: "skip", value: String(skip)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "latitudUsuario", value: String(latitudUsuario)),
            URLQueryItem(name: "longitudUsuario", value: String(longitudUsuario))
        ]

        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")
        request.setValue(localidad, forHTTPHeaderField: "localidad")

        let (data, _) = try await URLSession.shared.authorizedData(for: request)
        
        return try JSONDecoder().decode([ComercioDescuentos].self, from: data)
    }

    func buscarProductosPorPalabraClave(
        token: String,
        dispositivoID: String,
        localidad: String,
        palabraClave: String,
        skip: Int,
        limit: Int
    ) async throws -> [ComercioProductos] {
        
        guard var components = URLComponents(string: "\(comerciosURL)/buscarProductosPorPalabraClave") else { throw URLError(.badURL) }

        components.queryItems = [
            URLQueryItem(name: "palabraClave", value: palabraClave),
            URLQueryItem(name: "skip", value: String(skip)),
            URLQueryItem(name: "limit", value: String(limit))
        ]

        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")
        request.setValue(localidad, forHTTPHeaderField: "localidad")

        let (data, _) = try await URLSession.shared.authorizedData(for: request)
        return try JSONDecoder().decode([ComercioProductos].self, from: data)
    }

    func buscarProductosPorCategoriaSubcategoria(
        token: String,
        dispositivoID: String,
        localidad: String,
        categoria: String,
        subcategoria: String?,
        skip: Int,
        limit: Int,
        latitudUsuario: Double?,
        longitudUsuario: Double?
    ) async throws -> [ComercioProductos] {

        guard var components = URLComponents(string: "\(comerciosURL)/buscarProductosPorCategoriaSubcategoria") else {
            throw URLError(.badURL)
        }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "categoria", value: categoria),
            URLQueryItem(name: "skip", value: String(skip)),
            URLQueryItem(name: "limit", value: String(limit))
        ]

        if let subcategoria, !subcategoria.isEmpty {
            queryItems.append(URLQueryItem(name: "subcategoria", value: subcategoria))
        }

        if let latitudUsuario, let longitudUsuario {
            queryItems.append(URLQueryItem(name: "latitudUsuario", value: String(latitudUsuario)))
            queryItems.append(URLQueryItem(name: "longitudUsuario", value: String(longitudUsuario)))
        }

        components.queryItems = queryItems

        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")
        request.setValue(localidad, forHTTPHeaderField: "localidad")

        let (data, _) = try await URLSession.shared.authorizedData(for: request)
        return try JSONDecoder().decode([ComercioProductos].self, from: data)
    }

    func comercioAbierto(
        token: String,
        dispositivoID: String,
        idInterno: String
    ) async throws -> BooleanResponse {
        
        guard let url = URL(string: "\(comerciosURL)/abierto/\(idInterno)") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")

        let (data, response) = try await URLSession.shared.authorizedData(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200...299 ~= httpResponse.statusCode else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(BooleanResponse.self, from: data)
    }

    func modalidadesPago(
        token: String,
        dispositivoID: String,
        idInterno: String,
        tipoEntrega: String
    ) async throws -> ModalidadesPagoResponse {
        
        guard var components = URLComponents(string: "\(comerciosURL)/modalidadesPago/\(idInterno)") else {
            throw URLError(.badURL)
        }
        components.queryItems = [URLQueryItem(name: "tipoEntrega", value: tipoEntrega)]
        guard let url = components.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(dispositivoID, forHTTPHeaderField: "dispositivoID")

        let (data, response) = try await URLSession.shared.authorizedData(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200...299 ~= httpResponse.statusCode else {
            throw URLError(.badServerResponse)
        }

        return try JSONDecoder().decode(ModalidadesPagoResponse.self, from: data)
    }
}

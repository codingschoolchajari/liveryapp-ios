//
//  RecorridoTab.swift
//  livery
//
//  Created by Nicolas Matias Garay on 04/01/2026.
//
import SwiftUI

struct RecorridoTab: View {
    @ObservedObject var pedidosViewModel: PedidosViewModel
    
    var body: some View {
        let pedido = pedidosViewModel.pedidoSeleccionado
        let comercio = pedidosViewModel.comercioSeleccionado
        let recorrido = pedidosViewModel.recorridoSeleccionado
        let estado = EstadoPedido.desdeString(pedido?.estado?.nombre ?? "")
        let tipoEntrega = TipoEntrega.desdeString(pedido?.tipoEntrega ?? "")
        let repartidoresPropiosRegistrados = comercio?.repartidoresPropiosRegistrados ?? false

        // Se oculta el recorrido para Retiro en Comercio y para Envío Propio sin repartidores cargados
        let esRetiroOPropioSinRegistrar = tipoEntrega == .retiroEnComercio ||
            (tipoEntrega == .envioPropio && !repartidoresPropiosRegistrados)
        
        // Lógica de validación
        let habilitado = !esRetiroOPropioSinRegistrar &&
                         (estado == .enCamino || estado == .entregado) &&
                         pedido != nil && comercio != nil && recorrido != nil
        
        VStack {
            if habilitado,
               let pedido,
               let comercio,
               let recorrido,
               comercio.direccion.coordenadas.coordinates.count >= 2,
               pedido.direccion.coordenadas.coordinates.count >= 2 {
                GoogleMapTrackingView(
                    recorrido: recorrido,
                    coordComercio: comercio.direccion.coordenadas.toCoordinate(),
                    coordCliente: pedido.direccion.coordenadas.toCoordinate(),
                    tick: pedidosViewModel.recorridoTick
                )
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.verdePrincipal, lineWidth: 2)
                )
                .padding(4)
            } else if estado == .enCamino, pedido?.idRepartidor != nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color.verdePrincipal))
                    Text("Cargando recorrido...")
                        .font(.custom("Barlow", size: 14))
                        .bold()
                        .foregroundColor(.negro)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)
                .padding(.horizontal, 16)
                Spacer()
            } else {
                Text("Esta sección se habilitará cuando un repartidor haya sido asignado y el pedido se encuentre en camino.")
                    .font(.custom("Barlow", size: 14))
                    .bold()
                    .foregroundColor(.negro)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
                    .padding(.horizontal, 16)
                Spacer()
            }
        }
    }
}

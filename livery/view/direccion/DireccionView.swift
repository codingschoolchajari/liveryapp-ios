//
//  DireccionView.swift
//  livery
//
//  Created by Nicolas Matias Garay on 22/12/2025.
//
import SwiftUI
import GoogleMaps

struct DireccionView: View {

    @EnvironmentObject var perfilUsuarioState: PerfilUsuarioState
    @StateObject private var direccionViewModel = DireccionViewModel()

    var body: some View {
        VStack {
            if !direccionViewModel.gpsConectado {
                PantallaGpsRequerido(onAbrirAjustesGps: abrirAjustesGps)
            } else {
                switch direccionViewModel.permissionState {

                case .checking:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .denied:
                    LocationPermissionView()

                case .restricted:
                    VStack(spacing: 12) {
                        Text("Ubicación restringida")
                            .font(.custom("Barlow", size: 16))
                            .bold()
                            .foregroundColor(.negro)

                        Text("El acceso a la ubicación está restringido por el sistema.")
                            .font(.custom("Barlow", size: 16))
                            .bold()
                            .foregroundColor(.negro)
                            .multilineTextAlignment(.center)
                    }
                    .padding()

                case .granted:
                    FormularioDireccionView(direccionViewModel: direccionViewModel)
                }
            }
        }
        .background(Color.blanco)
        .task {
            direccionViewModel.ciudadSeleccionada = perfilUsuarioState.ciudadSeleccionada
            direccionViewModel.verificarPermisoUbicacion(perfilUsuarioState: perfilUsuarioState)
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.didBecomeActiveNotification
            )
        ) { _ in
            direccionViewModel.verificarPermisoUbicacion(perfilUsuarioState: perfilUsuarioState)
        }
    }

    private func abrirAjustesGps() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

struct PantallaGpsRequerido: View {
    let onAbrirAjustesGps: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("Para agregar una nueva dirección necesitás tener la ubicación del dispositivo activada.\n\nPor favor abrí los ajustes para encender el GPS.")
                .font(.custom("Barlow", size: 18))
                .bold()
                .foregroundColor(.negro)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer().frame(height: 40)

            Button(action: onAbrirAjustesGps) {
                Text("Encender GPS")
                    .font(.custom("Barlow", size: 18))
                    .bold()
                    .foregroundColor(.blanco)
                    .frame(maxWidth: .infinity)
                    .frame(height: 35)
                    .background(Color.verdePrincipal)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .padding(.horizontal, 60)
            }
            Spacer()
        }
    }
}

struct FormularioDireccionView: View {
    @EnvironmentObject var perfilUsuarioState: PerfilUsuarioState
    @EnvironmentObject var navManager: NavigationManager
    
    @ObservedObject var direccionViewModel: DireccionViewModel
    
    @FocusState private var campoEnFoco: Campos?

    private var camposDireccionHabilitados: Bool {
        direccionViewModel.coordenadas != nil
    }

    enum Campos {
        case calle, numero, departamento, indicaciones, celular
    }
    
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 8) {

                    MapaView(direccionViewModel: direccionViewModel)

                    if direccionViewModel.tipoFormulario == .complejoTermal {
                        if !direccionViewModel.mensajeBarrio.isEmpty {
                            Text(direccionViewModel.mensajeBarrio)
                                .font(.custom("Barlow", size: 14))
                                .bold()
                                .foregroundColor(.verdePrincipal)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 16)
                        }

                        FormularioComplejoTermal(
                            complejos: direccionViewModel.complejosTermales,
                            seleccionado: direccionViewModel.complejoSeleccionado,
                            departamento: $direccionViewModel.departamento,
                            onSeleccionarComplejo: { direccionViewModel.seleccionarComplejo($0) },
                            onSeleccionarOtro: { direccionViewModel.seleccionarOtroComplejo() }
                        )
                    } else {
                    // Toggle: Buscar Dirección / Cargar Manualmente / Ubicación Actual
                    if direccionViewModel.mostrarSoloUbicacionActual {
                        Button {
                            direccionViewModel.seleccionarModoUbicacionActual()
                        } label: {
                            Text("Ubicación Actual")
                                .font(.custom("Barlow", size: 10))
                                .bold()
                                .multilineTextAlignment(.center)
                                .foregroundColor(direccionViewModel.modoUbicacionActual ? Color.blanco : Color.grisSecundario)
                                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                                .background(direccionViewModel.modoUbicacionActual ? Color.verdePrincipal : Color.blanco)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.grisSecundario, lineWidth: 1))
                        .padding(.horizontal, 8)
                    } else {
                        HStack(spacing: 0) {
                            Button {
                                direccionViewModel.seleccionarModo(manual: false)
                            } label: {
                                Text("Buscar Dirección")
                                    .font(.custom("Barlow", size: 10))
                                    .bold()
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(!direccionViewModel.modoManual && !direccionViewModel.modoUbicacionActual ? Color.blanco : Color.grisSecundario)
                                    .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                                    .background(!direccionViewModel.modoManual && !direccionViewModel.modoUbicacionActual ? Color.verdePrincipal : Color.blanco)
                            }
                            Rectangle()
                                .fill(Color.grisSecundario)
                                .frame(width: 1, height: 36)
                            Button {
                                direccionViewModel.seleccionarModo(manual: true)
                            } label: {
                                Text("Cargar Manualmente")
                                    .font(.custom("Barlow", size: 10))
                                    .bold()
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(direccionViewModel.modoManual ? Color.blanco : Color.grisSecundario)
                                    .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                                    .background(direccionViewModel.modoManual ? Color.verdePrincipal : Color.blanco)
                            }
                            Rectangle()
                                .fill(Color.grisSecundario)
                                .frame(width: 1, height: 36)
                            Button {
                                direccionViewModel.seleccionarModoUbicacionActual()
                            } label: {
                                Text("Ubicación Actual")
                                    .font(.custom("Barlow", size: 10))
                                    .bold()
                                    .multilineTextAlignment(.center)
                                    .foregroundColor(direccionViewModel.modoUbicacionActual ? Color.blanco : Color.grisSecundario)
                                    .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                                    .background(direccionViewModel.modoUbicacionActual ? Color.verdePrincipal : Color.blanco)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.grisSecundario, lineWidth: 1))
                        .padding(.horizontal, 8)
                    }

                    // Buscador (solo en modo Buscar Dirección)
                    PlacesSearchBar(coordenadasInicialesGPS: direccionViewModel.coordenadasInicialesGPS) { place in
                        direccionViewModel.actualizarDesdePlace(place)
                    }
                    .opacity((direccionViewModel.modoManual || direccionViewModel.modoUbicacionActual) ? 0 : 1)
                    .allowsHitTesting(!direccionViewModel.modoManual && !direccionViewModel.modoUbicacionActual)
                    .zIndex(999)

                    // Calle | Número | Dpto (proporciones 2:1:1)
                    GeometryReader { geo in
                        let unit = (geo.size.width - 16) / 4.0
                        HStack(alignment: .top, spacing: 8) {

                            // Calle
                            let calleHabilitado = direccionViewModel.modoUbicacionActual ? false : (direccionViewModel.modoManual ? camposDireccionHabilitados : false)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Calle")
                                    .font(.custom("Barlow", size: 12))
                                    .bold()
                                    .foregroundColor(.negro)
                                TextField(
                                    text: Binding(
                                        get: { direccionViewModel.calle },
                                        set: { direccionViewModel.onCalleChange($0) }
                                    ),
                                    prompt: Text("").foregroundColor(.grisSecundario)
                                ) {}
                                .focused($campoEnFoco, equals: .calle)
                                .id(Campos.calle)
                                .tint(.verdePrincipal)
                                .autocapitalization(.words)
                                .disableAutocorrection(true)
                                .font(.custom("Barlow", size: 16))
                                .bold()
                                .foregroundColor(.negro)
                                .padding(12)
                                .background(calleHabilitado ? Color.blanco : Color.grisSurface)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .disabled(!calleHabilitado)
                            }
                            .frame(width: unit * 2)

                            // Número
                            let numHabilitado = direccionViewModel.modoUbicacionActual ? false : (direccionViewModel.modoManual ? camposDireccionHabilitados : !direccionViewModel.calle.isEmpty)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Número")
                                    .font(.custom("Barlow", size: 12))
                                    .bold()
                                    .foregroundColor(.negro)
                                TextField(
                                    text: Binding(
                                        get: { direccionViewModel.numero },
                                        set: { direccionViewModel.onNumeroChange($0) }
                                    ),
                                    prompt: Text("").foregroundColor(.grisSecundario)
                                ) {}
                                .focused($campoEnFoco, equals: .numero)
                                .id(Campos.numero)
                                .tint(.verdePrincipal)
                                .autocapitalization(.words)
                                .disableAutocorrection(true)
                                .font(.custom("Barlow", size: 16))
                                .bold()
                                .foregroundColor(.negro)
                                .padding(12)
                                .background(numHabilitado ? Color.blanco : Color.grisSurface)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .disabled(!numHabilitado)
                            }
                            .frame(width: unit)

                            // Dpto
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Dpto (edificios)")
                                    .font(.custom("Barlow", size: 12))
                                    .bold()
                                    .foregroundColor(.negro)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                TextField(
                                    text: $direccionViewModel.departamento,
                                    prompt: Text("").foregroundColor(.grisSecundario)
                                ) {}
                                .focused($campoEnFoco, equals: .departamento)
                                .id(Campos.departamento)
                                .tint(.verdePrincipal)
                                .autocapitalization(.words)
                                .disableAutocorrection(true)
                                .font(.custom("Barlow", size: 16))
                                .bold()
                                .foregroundColor(.negro)
                                .padding(12)
                                .background(Color.blanco)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .frame(width: unit)
                        }
                    }
                    .frame(height: 72)
                    }

                    // Indicaciones
                    VStack(alignment: .leading, spacing: 4) {
                        Text(direccionViewModel.modoUbicacionActual ? "Indicaciones de Entrega (obligatorio)" : "Indicaciones de Entrega (Opcional)")
                            .font(.custom("Barlow", size: 12))
                            .bold()
                            .foregroundColor(direccionViewModel.modoUbicacionActual ? .naranjaPrincipal : .negro)
                        TextEditor(text: $direccionViewModel.indicaciones)
                            .focused($campoEnFoco, equals: .indicaciones)
                            .id(Campos.indicaciones)
                            .scrollContentBackground(.hidden)
                            .background(Color.blanco)
                            .tint(.verdePrincipal)
                            .font(.custom("Barlow", size: 16))
                            .bold()
                            .foregroundColor(.negro)
                            .frame(minHeight: 35, maxHeight: 35)
                            .padding(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.grisSecundario, lineWidth: 1)
                            )
                            .onChange(of: direccionViewModel.indicaciones) { _, newValue in
                                if newValue.count > 200 {
                                    direccionViewModel.indicaciones = String(newValue.prefix(200))
                                }
                            }
                    }

                    // Celular
                    CelularFieldDireccion(
                        pais: direccionViewModel.celularPais,
                        numero: direccionViewModel.celularNumero,
                        onPaisChange: { direccionViewModel.onCelularPaisChange($0) },
                        onNumeroChange: { direccionViewModel.onCelularNumeroChange($0) }
                    )
                    .focused($campoEnFoco, equals: .celular)
                    .id(Campos.celular)
                    .padding(.horizontal, 30)

                    Text("Te contactaremos solo en caso de ser necesario.")
                        .font(.custom("Barlow", size: 12))
                        .bold()
                        .foregroundColor(.grisSecundario)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)

                    HStack {
                        Spacer()
                        Button {
                            guardarDireccion(
                                navManager: navManager,
                                perfilUsuarioState: perfilUsuarioState,
                                direccionViewModel: direccionViewModel
                            )
                        } label: {
                            Text("Guardar Dirección")
                                .font(.custom("Barlow", size: 16))
                                .bold()
                                .frame(width: 250, height: 40)
                                .foregroundColor(.blanco)
                                .background(esFormularioValido(direccionViewModel) ? Color.verdePrincipal : Color.grisSecundario)
                                .cornerRadius(16)
                        }
                        .disabled(!esFormularioValido(direccionViewModel))
                        Spacer()
                    }
                    .padding(.bottom, 20) // Un padding extra inferior para dar aire al teclado
                }
                .padding(.horizontal, 16)
            }
            .onChange(of: campoEnFoco) { _, nuevoCampo in
                if let campo = nuevoCampo {
                    withAnimation {
                        proxy.scrollTo(campo, anchor: .center)
                    }
                }
            }
            .alert("Advertencia", isPresented: $direccionViewModel.mostrarPopupAdvertencia) {
                Button("Cancelar", role: .cancel) {
                    direccionViewModel.ocultarPopupAdvertencia()
                }
                Button("Guardar Igualmente") {
                    guardarDireccionConfirmada(
                        navManager: navManager,
                        perfilUsuarioState: perfilUsuarioState,
                        direccionViewModel: direccionViewModel
                    )
                }
            } message: {
                Text("La calle y número indicados no coinciden con la posición marcada en el mapa.\n\nAconsejamos utilizar el buscador que se encuentra en la parte superior del mapa.")
            }
            .alert("Importante", isPresented: $direccionViewModel.mostrarAdvertencia) {
                Button("Entendido") {
                    direccionViewModel.mostrarAdvertencia = false
                }
            } message: {
                Text("La Ubicación en el Mapa debe coincidir con la Dirección Cargada.\n\nMover el Pin en el mapa para ajustarlo.")
            }
            .alert("Importante - Ubicación Actual", isPresented: $direccionViewModel.mostrarAvisoUbicacionActual) {
                Button("Entendido") {
                    direccionViewModel.mostrarAvisoUbicacionActual = false
                }
            } message: {
                Text("Usar esta opción solamente en barrios cerrados cuyas calles aún no están en Google Maps (como el Parque Termal, Barrio Militar o similares).")
            }
        }
    }
    
    private struct MapaView: View {
        @ObservedObject var direccionViewModel: DireccionViewModel
        
        var body: some View {
            ZStack {
                // 🗺️ MAPA (fondo)
                if direccionViewModel.coordenadas != nil {
                    GoogleMapView(coordenadas: $direccionViewModel.coordenadas)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(.verdePrincipal, lineWidth: 2)
                        )
                }
                // 📍 PIN CENTRADO (solo en modo normal y manual, no en Ubicación Actual)
                if !direccionViewModel.modoUbicacionActual {
                    Image("icono_ubicacion_mapa")
                        .resizable()
                        .frame(width: 60, height: 60)
                        .zIndex(1)
                }
            }
            .padding(8)
            .frame(height: 300)
        }
    }
    
    private func esFormularioValido(
        _ direccionViewModel: DireccionViewModel
    ) -> Bool {
        switch direccionViewModel.tipoFormulario {
        case .complejoTermal:
            return direccionViewModel.complejoSeleccionado != nil
                && !direccionViewModel.celularNumero.isEmpty
        case .ubicacionActual:
            return !direccionViewModel.calle.isEmpty
                && !direccionViewModel.numero.isEmpty
                && !direccionViewModel.celularNumero.isEmpty
                && !direccionViewModel.indicaciones.isEmpty
        case .normal:
            return !direccionViewModel.calle.isEmpty
                && !direccionViewModel.numero.isEmpty
                && !direccionViewModel.celularNumero.isEmpty
                && direccionViewModel.coordenadas != nil
        }
    }
    
    private func guardarDireccion(
        navManager: NavigationManager,
        perfilUsuarioState: PerfilUsuarioState,
        direccionViewModel: DireccionViewModel
    ) {
        Task {
            if let idDireccion = await direccionViewModel.guardarDireccion(
                perfilUsuarioState: perfilUsuarioState
            ) {
                await perfilUsuarioState.actualizarDireccionSeleccionada(idDireccion: idDireccion)
                await perfilUsuarioState.buscarUsuario()
                navManager.select(.home)
            }
        }
    }

    private func guardarDireccionConfirmada(
        navManager: NavigationManager,
        perfilUsuarioState: PerfilUsuarioState,
        direccionViewModel: DireccionViewModel
    ) {
        Task {
            if let idDireccion = await direccionViewModel.confirmarGuardar(
                perfilUsuarioState: perfilUsuarioState
            ) {
                await perfilUsuarioState.actualizarDireccionSeleccionada(idDireccion: idDireccion)
                await perfilUsuarioState.buscarUsuario()
                navManager.select(.home)
            }
        }
    }

    private struct CelularFieldDireccion: View {
        let pais: String
        let numero: String
        let onPaisChange: (String) -> Void
        let onNumeroChange: (String) -> Void

        private struct PaisCelular: Identifiable {
            let id = UUID()
            let iso: String
            let codigo: String
        }

        private let paises: [PaisCelular] = [
            PaisCelular(iso: "AR", codigo: "+54"),
            PaisCelular(iso: "BR", codigo: "+55"),
            PaisCelular(iso: "CL", codigo: "+56"),
            PaisCelular(iso: "UY", codigo: "+598"),
            PaisCelular(iso: "PY", codigo: "+595")
        ]

        var body: some View {
            let paisActual = paises.first { $0.codigo == pais } ?? paises[0]
            HStack(spacing: 8) {
                SelectorPais(
                    paises: paises,
                    paisActual: paisActual,
                    onPaisChange: onPaisChange
                )

                TextField(
                    text: Binding(
                        get: { numero },
                        set: { onNumeroChange($0) }
                    ),
                    prompt: Text("Sin 0 y sin 15")
                        .foregroundColor(.grisSecundario)
                        .font(.custom("Barlow", size: 16))
                ) {}
                .keyboardType(.numberPad)
                .font(.custom("Barlow", size: 16))
                .bold()
                .foregroundColor(.negro)
                .tint(.verdePrincipal)
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(Color.blanco)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.grisSecundario, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }

        private struct SelectorPais: View {
            let paises: [PaisCelular]
            let paisActual: PaisCelular
            let onPaisChange: (String) -> Void
            @State private var expanded = false

            var body: some View {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        BanderaView(iso: paisActual.iso)
                        Text(paisActual.codigo)
                            .font(.custom("Barlow", size: 13))
                            .bold()
                            .foregroundColor(.negro)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10))
                            .foregroundColor(.grisSecundario)
                    }
                    .frame(width: 80, height: 48)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                }
                .overlay(alignment: .bottomLeading) {
                    if expanded {
                        VStack(spacing: 0) {
                            ForEach(paises) { p in
                                Button {
                                    onPaisChange(p.codigo)
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        expanded = false
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        BanderaView(iso: p.iso)
                                        Text(p.codigo)
                                            .font(.custom("Barlow", size: 13))
                                            .bold()
                                            .foregroundColor(.negro)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 36)
                                }
                                if p.id != paises.last?.id {
                                    Divider()
                                }
                            }
                        }
                        .frame(width: 90)
                        .background(Color.blanco)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                        .shadow(radius: 4)
                        .offset(y: -48)
                        .zIndex(10)
                    }
                }
                .zIndex(expanded ? 10 : 0)
            }
        }

        private struct BanderaView: View {
            let iso: String
            var body: some View {
                AsyncImage(url: URL(string: "https://flagcdn.com/80x60/\(iso.lowercased()).png")) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 20, height: 15)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    } else {
                        Color.grisSurface
                            .frame(width: 20, height: 15)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
            }
        }
    }
}

private struct FormularioComplejoTermal: View {
    let complejos: [ComplejoTermal]
    let seleccionado: ComplejoTermal?
    @Binding var departamento: String
    let onSeleccionarComplejo: (ComplejoTermal) -> Void
    let onSeleccionarOtro: () -> Void

    @State private var estaExpandido = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Complejo Turístico")
                    .font(.custom("Barlow", size: 12))
                    .bold()
                    .foregroundColor(.negro)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                ComplejoDropdown(
                    complejos: complejos,
                    seleccionado: seleccionado,
                    estaExpandido: $estaExpandido,
                    onSeleccionarComplejo: onSeleccionarComplejo,
                    onSeleccionarOtro: onSeleccionarOtro
                )
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 4) {
                Text("Bungalow")
                    .font(.custom("Barlow", size: 12))
                    .bold()
                    .foregroundColor(.negro)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                TextField(
                    text: $departamento,
                    prompt: Text("").foregroundColor(.grisSecundario)
                ) {}
                .tint(.verdePrincipal)
                .autocapitalization(.words)
                .disableAutocorrection(true)
                .font(.custom("Barlow", size: 16))
                .bold()
                .foregroundColor(.negro)
                .padding(12)
                .frame(minHeight: 48)
                .background(Color.blanco)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.grisSecundario, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .frame(width: 100)
        }
        .zIndex(estaExpandido ? 100 : 0)
    }
}

private struct ComplejoDropdown: View {
    let complejos: [ComplejoTermal]
    let seleccionado: ComplejoTermal?
    @Binding var estaExpandido: Bool
    let onSeleccionarComplejo: (ComplejoTermal) -> Void
    let onSeleccionarOtro: () -> Void

    var body: some View {
        ZStack {
            Text(seleccionado?.nombre ?? "")
                .font(.custom("Barlow", size: 14))
                .bold()
                .foregroundColor(seleccionado != nil ? .negro : .grisSecundario)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 32)

            HStack {
                Spacer()
                Image(systemName: estaExpandido ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.grisSecundario)
                    .padding(.trailing, 16)
            }
        }
        .frame(height: 48)
        .background(Color.blanco)
        .clipShape(RoundedCorners(
            radius: 8,
            corners: estaExpandido ? [.topLeft, .topRight] : .allCorners
        ))
        .overlay(
            RoundedCorners(radius: 8, corners: estaExpandido ? [.topLeft, .topRight] : .allCorners)
                .stroke(Color.grisSecundario, lineWidth: 1)
        )
        .onTapGesture {
            withAnimation(.spring()) {
                estaExpandido.toggle()
            }
        }
        .overlay(alignment: .top) {
            if estaExpandido {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 48)

                    VStack(spacing: 0) {
                        Divider().background(Color.grisSecundario)

                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 0) {
                                ForEach(complejos) { complejo in
                                    Button(action: {
                                        onSeleccionarComplejo(complejo)
                                        withAnimation(.spring()) { estaExpandido = false }
                                    }) {
                                        Text(complejo.nombre)
                                            .font(.custom("Barlow", size: 14))
                                            .bold()
                                            .foregroundColor(.negro)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.vertical, 12)
                                            .padding(.horizontal, 20)
                                    }
                                }
                                Button(action: {
                                    onSeleccionarOtro()
                                    withAnimation(.spring()) { estaExpandido = false }
                                }) {
                                    Text("Otro Complejo")
                                        .font(.custom("Barlow", size: 14))
                                        .bold()
                                        .foregroundColor(.negro)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 12)
                                        .padding(.horizontal, 20)
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                        .gesture(DragGesture(minimumDistance: 0))
                    }
                    .background(Color.blanco)
                    .clipShape(RoundedCorners(radius: 8, corners: [.bottomLeft, .bottomRight]))
                    .overlay(
                        RoundedCorners(radius: 8, corners: [.bottomLeft, .bottomRight])
                            .stroke(Color.grisSecundario, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
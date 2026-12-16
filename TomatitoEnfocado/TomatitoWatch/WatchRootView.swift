//
//  WatchRootView.swift
//  TomatitoWatch
//
//  Cuatro páginas verticales: Ahora / Hoy / Iniciar / Alarmas, con los colores
//  de la web sobre fondo negro: anillos y cifras grandes.
//

import SwiftUI
import WatchKit

private func clock(_ seconds: Int) -> String {
    String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

/// Las páginas del reloj. Se pasa de una a otra deslizando o con el menú de las esquinas.
enum Pagina: Int {
    case ahora, hoy, pomodoros, alarmas, temporizadores

    /// Las dos pantallas de inicio, con el menú en las cuatro esquinas.
    var esInicio: Bool { self == .ahora || self == .hoy }

    var titulo: String {
        switch self {
        case .ahora, .hoy: return ""
        case .pomodoros: return "Pomodoros"
        case .alarmas: return "Alarmas"
        case .temporizadores: return "Temporizadores"
        }
    }
}

struct WatchRootView: View {
    @EnvironmentObject var store: WatchStore
    @State private var page: Pagina = {
        #if DEBUG
        // Solo desarrollo: `-page N` abre en esa página (para capturas).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-page"), i + 1 < args.count, let n = Int(args[i + 1]), let pagina = Pagina(rawValue: n) { return pagina }
        #endif
        return WatchStore.inicioResumenGuardado ? .hoy : .ahora
    }()
    /// El orden que se está mostrando. Cambia a la vez que `page`: si la página cambia
    /// después de reordenar, el TabView se queda en la antigua.
    @State private var resumenPrimero = WatchStore.inicioResumenGuardado

    var body: some View {
        if store.isLoggedIn {
            // La primera es la pantalla de inicio elegida en el iPhone: el contador o el
            // Resumen. Las demás van en el orden de las pestañas del iPhone.
            // Una sola NavigationStack y una sola barra para todas: con una por página la app
            // se cierra, y al pasar a la página de al lado quedaban los botones de la anterior.
            NavigationStack {
                TabView(selection: $page) {
                    if resumenPrimero {
                        TodayView().tag(Pagina.hoy)
                        NowView(page: $page).tag(Pagina.ahora)
                    } else {
                        NowView(page: $page).tag(Pagina.ahora)
                        TodayView().tag(Pagina.hoy)
                    }
                    PomodorosView(page: $page).tag(Pagina.pomodoros)
                    AlarmView().tag(Pagina.alarmas)
                    TemporizadoresView(page: $page).tag(Pagina.temporizadores)
                }
                .tabViewStyle(.verticalPage)
                .id(resumenPrimero)
                .navigationTitle(page.titulo)
                .toolbar { esquinasDeArriba }
                .overlay {
                    if page.esInicio { esquinasDeAbajo }
                }
            }
            // Si la cambian con el reloj abierto en una de las dos, se pasa a la elegida.
            .onChange(of: store.inicioResumen) { _, resumen in
                if page.esInicio { page = resumen ? .hoy : .ahora }
                resumenPrimero = resumen
            }
            .fontDesign(.rounded)
            .tint(Color.tomate)
            // Alarma sonando: como en el iPhone, solo se cierra con "Detener alarma"
            // (o si la detienen en la web o el iPhone).
            .alert(
                store.firingAlarma.map { "⏰ \($0.name)" } ?? "",
                isPresented: Binding(get: { store.firingAlarma != nil }, set: { _ in }),
                presenting: store.firingAlarma
            ) { alarma in
                Button("Detener alarma") { store.detenerAlarma(alarma) }
            } message: { alarma in
                Text(store.formatHora(alarma.time))
            }
        } else {
            VStack(spacing: 8) {
                Text("🍅").font(.largeTitle)
                Text("Abre Tomatito en tu iPhone e inicia sesión.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .fontDesign(.rounded)
        }
    }

    /// El menú principal: en las dos pantallas de inicio, un botón en cada esquina con el
    /// contador o el anillo en el centro, y los mismos iconos que las pestañas del iPhone.
    /// En las demás páginas, la flecha para volver. El sistema pasa la hora al centro.
    @ToolbarContentBuilder
    private var esquinasDeArriba: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if page.esInicio {
                BotonEsquina(nombre: "Pomodoros", icono: "timer") { page = .pomodoros }
            } else {
                BotonEsquina(nombre: "Volver", icono: "chevron.left") {
                    page = store.inicioResumen ? .hoy : .ahora
                }
            }
        }
        if page.esInicio {
            ToolbarItem(placement: .topBarTrailing) {
                BotonEsquina(nombre: "Temporizadores", icono: "hourglass") { page = .temporizadores }
            }
        }
    }

    /// Las de abajo no van en .bottomBar: en watchOS 10.2 a veces no salían al abrir la app.
    /// Mismo tamaño y sitio que las de arriba.
    private var esquinasDeAbajo: some View {
        HStack {
            BotonAbajo(icono: "alarm", nombre: "Alarmas") { page = .alarmas }
            Spacer()
            if page == .ahora, let featured = store.featured {
                AccionPrincipal(item: featured)
                Spacer()
            }
            // La pantalla de inicio que no se está viendo.
            if page == .ahora {
                BotonAbajo(icono: "circle.circle", nombre: "Hoy") { page = .hoy }
            } else {
                BotonAbajo(icono: nil, nombre: "Contador") { page = .ahora }
            }
        }
        .padding(.horizontal, 11)
        .frame(height: Esquinas.alto)
        .padding(.bottom, 9)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
    }
}

/// La franja de los botones de abajo. El sistema ya deja libre la mitad (el margen
/// de abajo de la pantalla, unos 24 pt); `extra` es lo que falta.
private enum Esquinas {
    static let alto: CGFloat = 48
    static let extra: CGFloat = 24
    /// Hueco al final de Contador y Hoy, para que lo último pueda subir hasta arriba sin
    /// que asome a medias lo de antes. Es un hueco y no más `extra`: con más margen
    /// (contentMargins) los botones de debajo del anillo dejaban de responder (watchOS 10.2).
    static let alFinal: CGFloat = 36
    /// La primera pantalla ocupa al menos la altura visible menos esto: lo de debajo empieza
    /// justo donde empieza la franja de abajo (en el de 45 mm: arriba 60, franja desde 189,
    /// 10 de espacio). Al abrir queda escondido y, al deslizar, sale pegado a lo de arriba.
    static let sobreLaFranja: CGFloat = 36
    /// Donde empieza la franja de abajo (un poco más abajo, por los bordes de los botones).
    static let tope: CGFloat = WKInterfaceDevice.current().screenBounds.height - alto - 9 + 4
    /// El ancho que queda entre las dos: pantalla menos margen, botón y aire a cada lado.
    static let hueco = WKInterfaceDevice.current().screenBounds.width - 2 * (11 + 36 + 4)
    /// Los anillos están medidos para el reloj de 45 mm (242 pt de alto). En los más
    /// pequeños se encogen para que los botones de abajo no tapen el texto.
    static let escala: CGFloat = {
        let alto = WKInterfaceDevice.current().screenBounds.height
        return min(1, max(0.7, 1 - (242 - alto) / 150))
    }()
}

// MARK: - Menú principal

private extension View {
    /// Lo que se ve al abrir, entre las cuatro esquinas. Lo de debajo empieza en la franja
    /// de abajo: ahí no se ve ni se puede tocar (seVaBajoLasEsquinas) y sale al deslizar.
    func primeraPantalla() -> some View {
        ZStack(alignment: .top) {
            Color.clear.containerRelativeFrame(.vertical) { alto, _ in alto - Esquinas.sobreLaFranja }
            self
        }
        .frame(maxWidth: .infinity)
    }

    /// Un anillo con sus textos, del tamaño que permite el reloj.
    func anillo(_ lado: CGFloat) -> some View {
        frame(width: lado, height: lado)
            .scaleEffect(Esquinas.escala)
            .frame(width: lado * Esquinas.escala, height: lado * Esquinas.escala)
    }

    /// Al llegar al final, lo último queda por encima de las esquinas de abajo.
    func hastaLasEsquinas() -> some View {
        contentMargins(.bottom, Esquinas.extra, for: .scrollContent)
    }

    /// Lo que se desliza por debajo de las esquinas de abajo se desvanece: entre los
    /// botones no quedan textos a medias. Solo para lo que va después de la primera
    /// pantalla (los textos del anillo de Hoy van entre las esquinas a propósito).
    func seVaBajoLasEsquinas() -> some View {
        let tope: CGFloat = Esquinas.tope
        return visualEffect { contenido, geo in
            let dentro: CGFloat = geo.frame(in: .global).maxY - tope
            let opacidad: Double = dentro <= 0 ? 1 : max(0, 1 - Double(dentro) / 16)
            return contenido.opacity(opacidad)
        }
    }
}

/// Botón redondo de la barra de arriba.
private struct BotonEsquina: View {
    var nombre: String
    var icono: String
    var accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Image(systemName: icono).foregroundStyle(Color.tomate)
        }
        .tint(Color.tomate.opacity(0.3))
        .accessibilityLabel(nombre)
    }
}

/// Botón redondo de abajo, sobre fondo negro para que no se mezcle con lo que pasa
/// por detrás al deslizar. Sin icono muestra el 🍅 de la pestaña Inicio del iPhone.
private struct BotonAbajo: View {
    var icono: String?
    var nombre: String
    var color: Color = .tomate
    var size: CGFloat = 36
    var accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Group {
                if let icono {
                    Image(systemName: icono).foregroundStyle(color)
                } else {
                    Text("🍅")
                }
            }
            .font(.system(size: size * 0.5, weight: .medium))
            .frame(width: size, height: size)
            .background(color.opacity(0.3), in: Circle())
            .background(Color.black, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nombre)
    }
}

/// Lo que más se toca del pomodoro, siempre a la vista entre las dos esquinas de
/// abajo: Pausar o Reanudar, o empezar la fase siguiente cuando espera el toque.
private struct AccionPrincipal: View {
    @EnvironmentObject var store: WatchStore
    var item: WatchActive

    var body: some View {
        if item.awaitingAdvance {
            boton("play.fill", .exito, item.advanceText) { await store.advancePhase(item) }
        } else if item.remaining > 0 || item.isPaused {
            boton(item.isPaused ? "play.fill" : "pause.fill", .pausa, item.isPaused ? "Reanudar" : "Pausar") {
                await store.togglePause(item)
            }
        }
    }

    private func boton(_ icono: String, _ color: Color, _ nombre: String, accion: @escaping () async -> Void) -> some View {
        BotonAbajo(icono: icono, nombre: nombre, color: color, size: 46) { Task { await accion() } }
    }
}

private extension WatchActive {
    /// Igual que el botón del cartón de la web cuando la fase no avanza sola.
    var advanceText: String { phase == "work" ? "¿Empezar Descanso?" : "¿Volver al Trabajo?" }
}

/// "Ahora", como el cartón de la web y el iPhone: el pomodoro destacado ⭐ va
/// grande y, si hay más en marcha, debajo sale la lista para elegir otro.
private struct NowView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Pagina

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                // Si solo hay temporizadores en marcha, van primero: en el reloj quedarían
                // escondidos debajo de "Sin pomodoro activo".
                if store.featured == nil && !store.temporizadores.isEmpty {
                    TemporizadoresList()
                }
                if let featured = store.featured {
                    FeaturedPomodoro(item: featured)
                    if !featured.awaitingAdvance && !featured.nextPhaseText.isEmpty {
                        Text(featured.nextPhaseText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .seVaBajoLasEsquinas()
                    }
                    if store.active.count > 1 {
                        ActivePomodorosList()
                    }
                } else {
                    IdleView(page: $page)
                }
                // Como en Inicio del iPhone y la web: los temporizadores debajo del pomodoro.
                if store.featured != nil && !store.temporizadores.isEmpty {
                    TemporizadoresList()
                }
                // Sin nada en marcha cabe todo en la pantalla: con el hueco quedaría a medio
                // deslizar al detener desde abajo.
                if store.featured != nil || !store.temporizadores.isEmpty {
                    Color.clear.frame(height: Esquinas.alFinal)
                }
            }
        }
        .hastaLasEsquinas()
    }
}

private struct FeaturedPomodoro: View {
    @EnvironmentObject var store: WatchStore
    var item: WatchActive

    var body: some View {
        let color = Color.tomate
        VStack(spacing: 4) {
            ZStack {
                ActivityRings(rings: [.init(progress: item.progress, color: color)], lineWidth: 10)
                VStack(spacing: -3) {
                    Text(item.isPaused ? "Pausado" : item.phaseLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(item.isPaused ? Color.pausa : color)
                        // Arriba el anillo se cierra: "Descanso largo" se encoge para no tocarlo.
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: 60)
                    Text(clock(item.remaining))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(item.totalLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .anillo(102)
            linea
        }
        .primeraPantalla()
        controls
    }

    /// Debajo del anillo: nombre y ciclo, o lo que pasa con la fase que terminó.
    @ViewBuilder
    private var linea: some View {
        if item.awaitingAdvance {
            Text(item.advanceText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.exito)
        } else if item.remaining == 0 && !item.isPaused {
            HStack(spacing: 6) {
                ProgressView().frame(width: 14, height: 14)
                Text("Avanzando de fase…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 3) {
                Text(item.name).lineLimit(1)
                Text("· Ciclo \(item.cycleLabel)").fixedSize()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// Pausar está siempre a la vista entre las esquinas (AccionPrincipal); el resto,
    /// en el orden de la web y el iPhone: Detener · Reiniciar.
    @ViewBuilder
    private var controls: some View {
        if !item.awaitingAdvance && (item.remaining > 0 || item.isPaused) {
            HStack(spacing: 16) {
                RoundControl(systemName: "stop.fill", color: .detener, label: "Detener") {
                    Task { await store.stop(item) }
                }
                RoundControl(systemName: "arrow.clockwise", color: .exito, label: "Reiniciar") {
                    Task { await store.restart(item) }
                }
            }
            .seVaBajoLasEsquinas()
        }
    }
}

/// Todos los pomodoros en marcha; al tocar uno pasa a ser el destacado ⭐
/// (se guarda en el servidor, como en la web y el iPhone).
private struct ActivePomodorosList: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pomodoros activos")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .seVaBajoLasEsquinas()
            ForEach(store.active) { item in
                let isPrincipal = item.pomodoroId == store.principalPomodoroId
                Button {
                    Task { await store.setPrincipal(item) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isPrincipal ? "star.fill" : "star")
                            .foregroundStyle(isPrincipal ? Color.principal : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            // El tiempo siempre entero; si no cabe, se acorta la fase.
                            HStack(spacing: 3) {
                                Text(item.isPaused ? "Pausado" : item.phaseLabel)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Text("· \(clock(item.remaining))")
                                    .monospacedDigit()
                                    .fixedSize()
                            }
                            .font(.caption2)
                            .foregroundStyle(item.isPaused ? Color.pausa : Color.tomate)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint(isPrincipal ? "" : "Destacar este pomodoro")
                .seVaBajoLasEsquinas()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sin nada en marcha, como el cartón "Sin pomodoro activo" de la web y el
/// iPhone: atajo para volver a empezar el último de hoy.
private struct IdleView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Pagina

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.tomate.opacity(0.25), lineWidth: 8)
                Text("--:--")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .anillo(60)
            Text("Sin pomodoro activo")
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let last = store.lastTodayPomodoro {
                Button {
                    Task { await store.start(last) }
                } label: {
                    Label("Reiniciar \"\(last.name)\"", systemImage: "arrow.clockwise")
                }
                .buttonStyle(BotonBajo())
            } else {
                Button("Iniciar uno") { page = .pomodoros }
                    .buttonStyle(BotonBajo())
            }
        }
    }
}

/// Botón ancho más bajo que el del sistema, para que quepa encima de las esquinas.
private struct BotonBajo: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.tomate)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 38 * Esquinas.escala)
            .background(Color.tomate.opacity(configuration.isPressed ? 0.4 : 0.25), in: Capsule())
    }
}

/// "Temporizadores activos", como en Inicio del iPhone: tiempo, estado y
/// Pausar · Reiniciar · Detener en cada uno.
private struct TemporizadoresList: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Temporizadores activos")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .seVaBajoLasEsquinas()
            ForEach(store.temporizadores) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "hourglass")
                            .foregroundStyle(Color.tomate)
                        Text(item.name)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(clock(item.remaining))
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                            Text(item.isPaused ? "Pausado" : "En marcha")
                                .font(.caption2)
                                .foregroundStyle(item.isPaused ? Color.pausa : Color.exito)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        RoundControl(systemName: item.isPaused ? "play.fill" : "pause.fill", color: .pausa,
                                     label: item.isPaused ? "Reanudar" : "Pausar", size: 30) {
                            Task { await store.togglePause(item) }
                        }
                        RoundControl(systemName: "arrow.clockwise", color: .exito, label: "Reiniciar", size: 30) {
                            Task { await store.restart(item) }
                        }
                        RoundControl(systemName: "stop.fill", color: .detener, label: "Detener", size: 30) {
                            Task { await store.stop(item) }
                        }
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .seVaBajoLasEsquinas()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Foco de hoy, como el Resumen del iPhone: un solo anillo que se cierra al
/// llegar a la meta diaria de Ajustes; el número sigue subiendo si se supera.
private struct TodayView: View {
    @EnvironmentObject var store: WatchStore

    private var meta: Int { max(1, store.goalMinutes) }
    private var minutos: Int { store.todayMinutes }

    private var detalle: String {
        if minutos > meta { return "¡Meta superada! +\(minutos - meta) min" }
        if minutos == meta { return "¡Meta cumplida!" }
        return "Faltan \(meta - minutos) min"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ring.primeraPantalla()
                HistorialHoy()
                Color.clear.frame(height: Esquinas.alFinal)
            }
        }
        .hastaLasEsquinas()
    }

    private var ring: some View {
        VStack(spacing: 4) {
            Text("Foco de hoy")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                ActivityRings(rings: [.init(progress: Double(minutos) / Double(meta), color: .tomate)], lineWidth: 14)
                VStack(spacing: -2) {
                    Text("\(minutos)")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("MIN").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.tomate)
                .padding(.horizontal, 22)
            }
            .anillo(100)
            // Van entre las dos esquinas de abajo.
            Group {
                Text("\(minutos) de \(meta) min")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                // "¡Meta superada! +25 min" no cabe en una línea.
                Text(detalle)
                    .font(.caption2)
                    .foregroundStyle(minutos >= meta ? Color.exito : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .minimumScaleFactor(0.7)
            .frame(width: Esquinas.hueco)
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tiempo en foco hoy: \(minutos) de \(meta) minutos. \(detalle)")
    }
}

/// "Historial de hoy", como en Inicio del iPhone: las últimas sesiones con
/// hora, duración y estado.
private struct HistorialHoy: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Historial de hoy")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .seVaBajoLasEsquinas()
            if store.historialHoy.isEmpty {
                Text("Ningún pomodoro hoy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .seVaBajoLasEsquinas()
            }
            ForEach(store.historialHoy) { sesion in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(sesion.name)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(sesion.stateLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(estadoColor(sesion.state))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text("\(store.formatHora(sesion.timeLabel)) · \(sesion.durationLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .seVaBajoLasEsquinas()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Colores del historial de la web: completado verde, cancelado rojo, otro ámbar.
    private func estadoColor(_ state: String) -> Color {
        switch state {
        case "completed": return .exito
        case "cancelled": return .cancelado
        default: return .pausa
        }
    }
}

/// Los pomodoros guardados, los mismos que en la web y el iPhone, se hayan creado
/// donde se hayan creado.
private struct PomodorosView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Pagina

    var body: some View {
        List {
            if store.pomodoros.isEmpty {
                FilaVacia(texto: "Sin pomodoros guardados.")
            }
            ForEach(store.pomodoros) { pomodoro in
                FilaIniciar(nombre: pomodoro.name,
                            detalle: "\(pomodoro.work) / \(pomodoro.shortBreak) / \(pomodoro.longBreak) min",
                            page: $page) {
                    Text("🍅")
                } iniciar: {
                    await store.start(pomodoro)
                }
            }
        }
    }
}

/// Los temporizadores guardados, también los mismos.
private struct TemporizadoresView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Pagina

    var body: some View {
        List {
            if store.temporizadoresGuardados.isEmpty {
                FilaVacia(texto: "Sin temporizadores guardados.")
            }
            ForEach(store.temporizadoresGuardados) { temporizador in
                FilaIniciar(nombre: temporizador.name,
                            detalle: temporizador.durationLabel ?? "\(temporizador.duration) s",
                            page: $page) {
                    Image(systemName: "hourglass").foregroundStyle(Color.tomate)
                } iniciar: {
                    await store.start(temporizador)
                }
            }
        }
    }
}

private struct FilaVacia: View {
    @EnvironmentObject var store: WatchStore
    var texto: String

    var body: some View {
        Text(store.isLoading ? "Cargando…" : texto)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// Una fila con su icono; al tocarla se inicia y se vuelve a "Ahora".
private struct FilaIniciar<Icono: View>: View {
    var nombre: String
    var detalle: String
    @Binding var page: Pagina
    @ViewBuilder var icono: Icono
    var iniciar: () async -> Void

    var body: some View {
        Button {
            page = .ahora
            Task { await iniciar() }
        } label: {
            HStack(spacing: 10) {
                icono
                    .frame(width: 34, height: 34)
                    .background(Color.tomate.opacity(0.25), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(nombre).font(.headline).lineLimit(1)
                    Text(detalle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listRowBackground(Color.white.opacity(0.12).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
    }
}

/// Todas las alarmas, como la pestaña Alarmas del iPhone: hora (con el formato de
/// Ajustes), nombre, repetición e interruptor. Cuando una suena, sale el aviso
/// con "Detener alarma".
private struct AlarmView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if store.alarmas.isEmpty {
                    Text(store.isLoading ? "Cargando…" : "Todavía no has creado ninguna alarma.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(store.alarmas) { alarma in
                    Toggle(isOn: Binding(
                        get: { alarma.isOn },
                        set: { _ in Task { await store.toggle(alarma) } }
                    )) {
                        VStack(alignment: .leading, spacing: 0) {
                            // "07:00:00" → "07:00" o "7:00 AM"
                            Text(store.formatHora(String(alarma.time.prefix(5))))
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text(alarma.name)
                                .font(.footnote)
                                .lineLimit(1)
                            Text(alarma.repeatLabel ?? "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .opacity(alarma.isOn ? 1 : 0.5)
                    }
                    .tint(Color.exito)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if let error = store.errorMessage {
                    Text(error).font(.caption2).foregroundStyle(Color.tomate)
                }
            }
        }
    }
}

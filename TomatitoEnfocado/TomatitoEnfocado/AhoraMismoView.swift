//
//  AhoraMismoView.swift
//  TomatitoEnfocado
//
//  Pestaña "Inicio" (antes "Inicio" + "Ahora mismo" por separado): control en
//  vivo — la pantalla más importante. Muestra el pomodoro activo, los
//  temporizadores activos, las próximas alarmas y el historial de hoy, con la
//  foto de perfil arriba, y se resincroniza con el servidor cada 15s.
//

import SwiftUI

func timeString(_ seconds: Int) -> String {
    let total = max(0, seconds)
    return String(format: "%02d:%02d", total / 60, total % 60)
}

struct CircularTimerRing: View {
    var progress: Double
    var track: Color = Color.gray.opacity(0.15)
    var fill: Color = .red

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: 16)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(fill, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.9), value: progress)
        }
    }
}

struct AhoraMismoView: View {
    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var activeTimer: ActiveTimerStore
    @EnvironmentObject var activeTemporizadores: ActiveTemporizadoresStore
    @EnvironmentObject var alarmScheduler: AlarmScheduler

    @State private var upcomingAlarmas: [UpcomingAlarma] = []
    @State private var historial: [SesionHistorial] = []
    @State private var pomodoros: [Pomodoro] = []
    @State private var lastPomodoroId: Int?
    @State private var showingCreate = false
    @State private var cuenta: CuentaInfo?
    @State private var showingPerfil = false
    @ObservedObject private var ajustes = AjustesStore.shared
    @AppStorage(InicioPrefs.estiloKey) private var estilo = InicioEstilo.clasico.rawValue
    @AppStorage(InicioPrefs.metaKey) private var meta = InicioPrefs.metaPorDefecto
    @State private var minutosHoy = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    vistaToggle
                        .padding(.bottom, -16)

                    if estilo == InicioEstilo.resumen.rawValue {
                        resumenTop
                    } else if activeTimer.items.isEmpty {
                        IdlePomodoroCard(
                            lastPomodoro: lastUsedPomodoro,
                            onCreate: { showingCreate = true },
                            onRestart: { pomodoro in Task { await activeTimer.start(pomodoro: pomodoro) } }
                        )
                        .padding(.horizontal)
                    } else {
                        VStack(spacing: 16) {
                            // Un solo anel grande — el pomodoro "principal" (⭐), igual
                            // que en la web: persiste en el servidor y se puede elegir
                            // desde la lista de abajo. Los demás siguen corriendo detrás.
                            if let featured = activeTimer.featured {
                                ActivePomodoroCard(item: featured)
                            }

                            if activeTimer.items.count > 1 {
                                PomodoroSwitcherList()
                            }
                        }
                        .padding(.horizontal)

                        if let errorMessage = activeTimer.errorMessage {
                            Text(errorMessage)
                                .foregroundStyle(.red)
                                .font(.footnote)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Temporizadores activos").font(.headline)
                        VStack(spacing: 0) {
                            if activeTemporizadores.items.isEmpty {
                                Text("Ninguno en marcha.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            } else {
                                ForEach(Array(activeTemporizadores.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().padding(.leading) }
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle().fill(Color.red.opacity(0.12))
                                            Image(systemName: "hourglass")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.red)
                                        }
                                        .frame(width: 32, height: 32)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name).font(.subheadline.weight(.medium))
                                            HStack(spacing: 6) {
                                                Text(timeString(item.secondsLeft))
                                                    .monospacedDigit()
                                                Text(item.isPaused ? "· Pausado" : "· En marcha")
                                                    .foregroundStyle(item.isPaused ? .orange : .green)
                                            }
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            Task { await activeTemporizadores.togglePause(item) }
                                        } label: {
                                            Image(systemName: item.isPaused ? "play.fill" : "pause.fill")
                                        }
                                        .buttonStyle(.bordered)
                                        Button {
                                            Task { await activeTemporizadores.restart(item) }
                                        } label: {
                                            Image(systemName: "arrow.clockwise")
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.gray)
                                        Button {
                                            Task { await activeTemporizadores.stop(item) }
                                        } label: {
                                            Image(systemName: "stop.fill")
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.gray)
                                    }
                                    .padding()
                                }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Próximas alarmas").font(.headline)
                        VStack(spacing: 0) {
                            if upcomingAlarmas.isEmpty {
                                Text("Ninguna programada.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            } else {
                                ForEach(Array(upcomingAlarmas.enumerated()), id: \.element.id) { index, alarma in
                                    if index > 0 { Divider().padding(.leading) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(alarma.name).font(.subheadline)
                                            if let dia = alarma.dayLabel, dia != "Hoy" {
                                                Text(dia)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(formatHora(alarma.time))
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                        Text("Activada")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                    .padding()
                                }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Historial de hoy").font(.headline)
                            Spacer()
                            NavigationLink("Ver todo") {
                                HistorialView()
                            }
                            .font(.subheadline)
                        }
                        VStack(spacing: 0) {
                            if historial.isEmpty {
                                Text("Ningún pomodoro hoy.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            } else {
                                ForEach(Array(historial.enumerated()), id: \.element.id) { index, sesion in
                                    if index > 0 { Divider().padding(.leading) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(sesion.name).font(.subheadline)
                                            Text("\(formatHora(sesion.timeLabel)) · \(sesion.durationLabel)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(sesion.stateLabel)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(historialColor(sesion.state))
                                    }
                                    .padding()
                                }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                }
                .padding(.top, 8)
                .padding(.bottom, 48)
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .miniPomodoroBar(hidden: estilo != InicioEstilo.resumen.rawValue)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingPerfil, onDismiss: { Task { await loadCuenta() } }) {
                PerfilView()
                    .environmentObject(session)
            }
            .task { await loadCuenta() }
            .task(id: alarmScheduler.detenciones) { await loadUpcomingAlarmas() }
            .task { await loadHistorial() }
            .task { await loadPomodoros() }
            .sheet(isPresented: $showingCreate) {
                CreatePomodoroView(
                    pomodoros: pomodoros,
                    onCreated: { Task { await loadPomodoros() } },
                    onStart: { pomodoro in
                        showingCreate = false
                        Task { await activeTimer.start(pomodoro: pomodoro) }
                    },
                    startAfterCreate: true
                )
                .environmentObject(session)
            }
            .task { await resyncLoop() }
            .task { await resyncListasLoop() }
            // Al detener o terminar un pomodoro el servidor crea la sesión del
            // historial: se recarga para que aparezca sin esperar un refresh manual.
            .onChange(of: activeTimer.items.count) { _, _ in
                Task {
                    await loadHistorial()
                    await loadPomodoros()
                }
            }
            .onChange(of: activeTimer.items.filter(\.isFinished).count) { _, _ in Task { await loadHistorial() } }
            .refreshable {
                await loadUpcomingAlarmas()
                await loadHistorial()
                await activeTimer.resyncFromServer()
                await activeTemporizadores.resyncFromServer()
            }
        }
    }

    /// Selector discreto (solo iconos, a la derecha) para cambiar entre el contador
    /// y el resumen sin ir a Ajustes.
    private var vistaToggle: some View {
        Picker("Pantalla de inicio", selection: $estilo.animation(.easeInOut(duration: 0.25))) {
            Image(systemName: "timer")
                .accessibilityLabel("Contador")
                .tag(InicioEstilo.clasico.rawValue)
            Image(systemName: "circle.circle")
                .accessibilityLabel("Resumen")
                .tag(InicioEstilo.resumen.rawValue)
        }
        .pickerStyle(.segmented)
        .frame(width: 88)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal)
    }

    /// Vista "Resumen" (estilo Fitness): anillo con el foco de hoy. El pomodoro en
    /// marcha se ve en la barra roja de abajo y se abre con un toque.
    private var resumenTop: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Foco de hoy").font(.headline)
            FocoHoyCard(minutos: minutosHoy, meta: max(1, meta))
            if activeTimer.items.isEmpty {
                IniciarPomodoroRow(
                    // Si hoy aún no se ha usado ninguno, se ofrece el primero guardado.
                    pomodoro: lastUsedPomodoro ?? pomodoros.first,
                    esUltimo: lastUsedPomodoro != nil,
                    onStart: { pomodoro in Task { await activeTimer.start(pomodoro: pomodoro) } },
                    onCreate: { showingCreate = true }
                )
            }
            if let errorMessage = activeTimer.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.footnote)
            }
        }
        .padding(.horizontal)
    }

    /// Título del app + foto de perfil, agrupados y centrados arriba.
    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("🍅")
                Text("Tomatito").foregroundStyle(.red)
                Text("Enfocado").foregroundStyle(.primary)
            }
            .font(.system(size: 24, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            Button {
                showingPerfil = true
            } label: {
                ProfileAvatar(url: cuenta?.avatarURL, email: cuenta?.email ?? session.username, size: 44)
            }
            .accessibilityLabel("Mi perfil")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .top))
    }

    private func loadCuenta() async {
        cuenta = try? await session.client.request("mi-cuenta")
    }

    /// El pomodoro usado más recientemente, para "Reiniciar «último»" (como en la web).
    private var lastUsedPomodoro: Pomodoro? {
        pomodoros.first { $0.id == lastPomodoroId }
    }

    private func loadPomodoros() async {
        if let loaded: [Pomodoro] = try? await session.client.request("pomodoros") {
            pomodoros = loaded
        }
        // Igual que el dashboard web: "Reiniciar el último" sale de `last_today`
        // (último pomodoro iniciado hoy). `data` de /current puede apuntar a un
        // timer huérfano de un pomodoro ya borrado, así que no se usa para esto.
        struct Current: Decodable {
            struct Last: Decodable {
                @FlexibleInt var id: Int
            }
            var lastToday: Last?
        }
        let current: Current? = try? await session.client.requestFull("current")
        lastPomodoroId = current?.lastToday?.id
    }

    private func historialColor(_ state: String) -> Color {
        switch state {
        case "completed": return .green
        case "cancelled": return .red
        default: return .orange
        }
    }

    private func loadHistorial() async {
        do {
            let page: HistorialPage = try await session.client.requestFull("history-sesiones?per_page=4")
            historial = page.data
        } catch {
            // Silencioso: esta sección es solo un preview, no bloquea la pantalla.
        }
        await loadFocoHoy()
    }

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Minutos en foco de hoy (mismo dato del resumen del historial que usa el Watch).
    private func loadFocoHoy() async {
        let day = Self.isoDay.string(from: Date())
        do {
            let page: HistorialPage = try await session.client.requestFull("history-sesiones?date_from=\(day)&date_to=\(day)&per_page=1")
            minutosHoy = page.summary.minutos
        } catch {
            // Silencioso: si falla se queda el último valor.
        }
    }

    private func loadUpcomingAlarmas() async {
        do {
            let respuesta: UpcomingAlarmas = try await session.client.requestFull("alarmas/upcoming")
            upcomingAlarmas = respuesta.proximas ?? respuesta.data ?? []
        } catch {
            // Silencioso: esta sección es solo un preview, no bloquea la pantalla.
        }
    }

    /// "El móvil escucha estado, el servidor es la fuente de verdad": mientras
    /// esta pantalla está visible, se contrasta el estado local con el
    /// servidor cada 15s (y también al abrir la pantalla).
    private func resyncLoop() async {
        while !Task.isCancelled {
            await activeTimer.resyncFromServer()
            await activeTemporizadores.resyncFromServer()
            try? await Task.sleep(nanoseconds: 15_000_000_000)
        }
    }

    /// Lo mismo con las alarmas, los pomodoros guardados y el historial, para que
    /// aparezca lo creado, cambiado o terminado en la web o en el reloj. Va aparte
    /// para no retrasar lo que está en marcha.
    private func resyncListasLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            await loadUpcomingAlarmas()
            await loadPomodoros()
            await loadHistorial()
        }
    }

}

/// Tarjeta roja de "Sin pomodoro activo" — mismo diseño que la del dashboard web.
struct IdlePomodoroCard: View {
    var lastPomodoro: Pomodoro?
    var onCreate: () -> Void
    var onRestart: (Pomodoro) -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 18) {
                HStack(spacing: 12) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                    Text("Sin pomodoro activo")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                }

                ZStack {
                    Circle().stroke(Color.white.opacity(0.28), lineWidth: 10)
                    Text("--:--")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .frame(width: 140, height: 140)

                HStack(spacing: 12) {
                    Button(action: onCreate) {
                        Image(systemName: "plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Color.white.opacity(0.2))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1.5))
                    }
                    if let lastPomodoro {
                        Button { onRestart(lastPomodoro) } label: {
                            Label("Reiniciar \"\(lastPomodoro.name)\"", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(height: 46)
                                .background(Color.white.opacity(0.2))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 1.5))
                        }
                    }
                }
            }
            .padding(.vertical, 24)
            .padding(.horizontal)
            .frame(maxWidth: .infinity)

            Text("En espera")
                .font(.footnote)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.12))
        }
        .background(
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.41, blue: 0.41), Color(red: 0.95, green: 0.28, blue: 0.32)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
    }
}

/// Lista compacta de todos los pomodoros activos, con una estrella para
/// elegir cuál se destaca arriba en el anel grande — igual que la lista
/// "Pomodoros activos" + el switcher ⭐ de la web.
struct PomodoroSwitcherList: View {
    @EnvironmentObject var activeTimer: ActiveTimerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pomodoros activos").font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(activeTimer.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading) }
                    HStack(spacing: 12) {
                        Button {
                            Task { await activeTimer.setPrincipal(pomodoroId: item.pomodoroId) }
                        } label: {
                            Image(systemName: item.pomodoroId == activeTimer.principalPomodoroId ? "star.fill" : "star")
                                .foregroundStyle(item.pomodoroId == activeTimer.principalPomodoroId ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.subheadline.weight(.medium))
                            HStack(spacing: 6) {
                                Text(item.phaseLabel)
                                Text("·")
                                Text(timeString(item.secondsLeft)).monospacedDigit()
                                if item.isPaused {
                                    Text("· Pausado").foregroundStyle(.orange)
                                }
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await activeTimer.togglePause(item) }
                        } label: {
                            Image(systemName: item.isPaused ? "play.fill" : "pause.fill")
                        }
                        .buttonStyle(.bordered)
                        Button {
                            Task { await activeTimer.stop(item) }
                        } label: {
                            Image(systemName: "stop.fill")
                        }
                        .buttonStyle(.bordered)
                        .tint(.gray)
                        Button {
                            Task { await activeTimer.restart(item) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(.gray)
                    }
                    .padding()
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Una tarjeta por pomodoro activo. Varias pueden aparecer a la vez en
/// "Ahora mismo" — cada una controla solo su propio timer_id.
struct ActivePomodoroCard: View {
    @EnvironmentObject var activeTimer: ActiveTimerStore
    var item: ActivePomodoroItem

    var body: some View {
        VStack(spacing: 14) {
            if item.isFinished {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("¡\(item.name) completo!")
                        .font(.headline)
                    Button("Cerrar") { activeTimer.dismissFinished(item) }
                        .buttonStyle(.bordered)
                }
                .padding(.vertical, 8)
            } else {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(.white)

                ZStack {
                    CircularTimerRing(progress: item.progress, track: .white.opacity(0.28), fill: .white)
                        .frame(width: 140, height: 140)
                    VStack(spacing: 4) {
                        Text(item.phaseLabel)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                        Text(timeString(item.secondsLeft))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("Ciclo \(item.cycleLabel)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }

                if !item.nextPhaseText.isEmpty {
                    Text(item.nextPhaseText)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.9))
                }

                if item.secondsLeft <= 0 {
                    if item.autoStart && !item.pauseOnEnd {
                        // Igual que en la web: con auto_start=1 y pause_on_end=0
                        // la fase avanza sola (ya disparada por el ticker) — no
                        // se muestra el botón para no duplicar el avance.
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("Avanzando de fase...")
                        }
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .tint(.white)
                    } else {
                        Button("Avanzar fase") {
                            Task { await activeTimer.advancePhase(item) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(Color(red: 0.95, green: 0.28, blue: 0.32))
                    }
                } else {
                    HStack(spacing: 12) {
                        Button(item.isPaused ? "Reanudar" : "Pausar") {
                            Task { await activeTimer.togglePause(item) }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button("Detener") {
                            Task { await activeTimer.stop(item) }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        // Como el ↻ del cartón de la web: vuelve a empezar desde el principio.
                        Button("Reiniciar") {
                            Task { await activeTimer.restart(item) }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.41, blue: 0.41), Color(red: 0.95, green: 0.28, blue: 0.32)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
    }
}

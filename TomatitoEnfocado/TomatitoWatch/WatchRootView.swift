//
//  WatchRootView.swift
//  TomatitoWatch
//
//  Cuatro páginas verticales: Ahora / Hoy / Iniciar / Alarmas, con el estilo de
//  Fitness: fondo negro, anillos y cifras grandes de colores.
//

import SwiftUI

private func clock(_ seconds: Int) -> String {
    String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

/// Color de cada fase: trabajo en rojo, descansos en verde y cian.
private func phaseColor(_ phase: String) -> Color {
    switch phase {
    case "short_break": return .fitGreen
    case "long_break": return .fitCyan
    default: return .fitRed
    }
}

struct WatchRootView: View {
    @EnvironmentObject var store: WatchStore
    @State private var page: Int = {
        #if DEBUG
        // Solo desarrollo: `-page N` abre en esa página (para capturas).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-page"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        #endif
        return 0
    }()

    var body: some View {
        if store.isLoggedIn {
            TabView(selection: $page) {
                NowView(page: $page).tag(0)
                TodayView().tag(1)
                StartView(page: $page).tag(2)
                AlarmView().tag(3)
            }
            .tabViewStyle(.verticalPage)
            .fontDesign(.rounded)
            .tint(Color.fitRed)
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
}

/// "Ahora", como el cartón de la web y el iPhone: el pomodoro destacado ⭐ va
/// grande y, si hay más en marcha, debajo sale la lista para elegir otro.
private struct NowView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Int

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let featured = store.featured {
                    FeaturedPomodoro(item: featured)
                    if !featured.awaitingAdvance && !featured.nextPhaseText.isEmpty {
                        Text(featured.nextPhaseText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if store.active.count > 1 {
                        ActivePomodorosList()
                    }
                } else {
                    IdleView(page: $page)
                }
                // Como en Inicio del iPhone y la web: los temporizadores debajo del pomodoro.
                if !store.temporizadores.isEmpty {
                    TemporizadoresList()
                }
            }
        }
    }
}

private struct FeaturedPomodoro: View {
    @EnvironmentObject var store: WatchStore
    var item: WatchActive

    var body: some View {
        let color = phaseColor(item.phase)
        VStack(spacing: 4) {
            ZStack {
                ActivityRings(rings: [.init(progress: item.progress, color: color)], lineWidth: 10)
                VStack(spacing: 0) {
                    Text(item.isPaused ? "Pausado" : item.phaseLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(item.isPaused ? Color.orange : color)
                        // "Descanso corto" no cabe entero en lo alto del anillo.
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: 70)
                    Text(clock(item.remaining))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(item.totalLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 108, height: 108)
            HStack(spacing: 3) {
                Text(item.name).lineLimit(1)
                Text("· Ciclo \(item.cycleLabel)").fixedSize()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            controls
        }
    }

    @ViewBuilder
    private var controls: some View {
        if item.awaitingAdvance {
            // Igual que el botón del cartón de la web cuando la fase no avanza sola.
            Button {
                Task { await store.advancePhase(item) }
            } label: {
                Label(item.phase == "work" ? "¿Empezar Descanso?" : "¿Volver al Trabajo?", systemImage: "play.fill")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .tint(phaseColor(item.nextPhase))
        } else if item.remaining == 0 && !item.isPaused {
            HStack(spacing: 6) {
                ProgressView().frame(width: 16, height: 16)
                Text("Avanzando de fase…")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(height: 44)
        } else {
            // Mismo orden que la web y el iPhone: Pausar · Detener · Reiniciar.
            HStack(spacing: 10) {
                RoundControl(systemName: item.isPaused ? "play.fill" : "pause.fill", color: .yellow,
                             label: item.isPaused ? "Reanudar" : "Pausar") {
                    Task { await store.togglePause(item) }
                }
                RoundControl(systemName: "stop.fill", color: .fitRed, label: "Detener") {
                    Task { await store.stop(item) }
                }
                RoundControl(systemName: "arrow.clockwise", color: .white, label: "Reiniciar") {
                    Task { await store.restart(item) }
                }
            }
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
            ForEach(store.active) { item in
                let isPrincipal = item.pomodoroId == store.principalPomodoroId
                Button {
                    Task { await store.setPrincipal(item) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isPrincipal ? "star.fill" : "star")
                            .foregroundStyle(isPrincipal ? Color.yellow : Color.secondary)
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
                            .foregroundStyle(item.isPaused ? Color.orange : phaseColor(item.phase))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint(isPrincipal ? "" : "Destacar este pomodoro")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sin nada en marcha, como el cartón "Sin pomodoro activo" de la web y el
/// iPhone: atajo para volver a empezar el último de hoy.
private struct IdleView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Int

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.fitRed.opacity(0.25), lineWidth: 8)
                Text("--:--")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 64, height: 64)
            Text("Sin pomodoro activo")
                .font(.headline)
                .multilineTextAlignment(.center)
            if let last = store.lastTodayPomodoro {
                Button {
                    Task { await store.start(last) }
                } label: {
                    Label("Reiniciar \"\(last.name)\"", systemImage: "arrow.clockwise")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .tint(Color.fitRed)
            }
            Button("Iniciar uno") { page = 2 }
                .tint(store.lastTodayPomodoro == nil ? Color.fitRed : Color.gray)
        }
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
            ForEach(store.temporizadores) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "hourglass")
                            .foregroundStyle(Color.fitRed)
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
                                .foregroundStyle(item.isPaused ? Color.orange : Color.fitGreen)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        RoundControl(systemName: item.isPaused ? "play.fill" : "pause.fill", color: .yellow,
                                     label: item.isPaused ? "Reanudar" : "Pausar", size: 30) {
                            Task { await store.togglePause(item) }
                        }
                        RoundControl(systemName: "arrow.clockwise", color: .white, label: "Reiniciar", size: 30) {
                            Task { await store.restart(item) }
                        }
                        RoundControl(systemName: "stop.fill", color: .fitRed, label: "Detener", size: 30) {
                            Task { await store.stop(item) }
                        }
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                ring
                HistorialHoy()
            }
        }
    }

    private var ring: some View {
        VStack(spacing: 4) {
            Text("Foco de hoy")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                ActivityRings(rings: [.init(progress: Double(minutos) / Double(meta), color: .fitRed)], lineWidth: 14)
                VStack(spacing: -2) {
                    Text("\(minutos)")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("MIN").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.fitRed)
                .padding(.horizontal, 22)
            }
            .frame(width: 116, height: 116)
            Text("\(minutos) de \(meta) min")
                .font(.footnote.weight(.semibold))
            Text(detalle)
                .font(.caption2)
                .foregroundStyle(minutos >= meta ? Color.fitGreen : Color.secondary)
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
            if store.historialHoy.isEmpty {
                Text("Ningún pomodoro hoy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Mismos colores que el iPhone: completado verde, cancelado rojo, otro naranja.
    private func estadoColor(_ state: String) -> Color {
        switch state {
        case "completed": return .fitGreen
        case "cancelled": return .fitRed
        default: return .orange
        }
    }
}

private struct StartView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Int

    var body: some View {
        List {
            if store.pomodoros.isEmpty {
                Text(store.isLoading ? "Cargando…" : "Sin pomodoros guardados.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.pomodoros) { pomodoro in
                Button {
                    page = 0
                    Task { await store.start(pomodoro) }
                } label: {
                    HStack(spacing: 10) {
                        Text("🍅")
                            .frame(width: 34, height: 34)
                            .background(Color.fitRed.opacity(0.25), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pomodoro.name).font(.headline).lineLimit(1)
                            Text("\(pomodoro.work) / \(pomodoro.shortBreak) / \(pomodoro.longBreak) min")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.white.opacity(0.12).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
            }
        }
        .navigationTitle("Iniciar")
    }
}

/// "Próximas alarmas", como en Inicio del iPhone, con el formato de hora de
/// Ajustes. Cuando una suena, sale el aviso con "Detener alarma".
private struct AlarmView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Label("Próximas alarmas", systemImage: "alarm.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fitRed)
                if store.alarmas.isEmpty {
                    Text("Ninguna programada.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(store.alarmas) { alarma in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.formatHora(alarma.time))
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(alarma.name)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if let error = store.errorMessage {
                    Text(error).font(.caption2).foregroundStyle(Color.fitRed)
                }
            }
        }
    }
}

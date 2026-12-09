//
//  WatchRootView.swift
//  TomatitoWatch
//
//  Cuatro páginas verticales: Ahora / Hoy / Iniciar / Alarma, con el estilo de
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

private struct NowView: View {
    @EnvironmentObject var store: WatchStore
    @Binding var page: Int

    var body: some View {
        if store.active.isEmpty {
            VStack(spacing: 8) {
                ZStack {
                    Circle().stroke(Color.fitRed.opacity(0.25), lineWidth: 10)
                    Image(systemName: "timer")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.fitRed)
                }
                .frame(width: 72, height: 72)
                Text("Nada en marcha").font(.headline)
                Button("Iniciar uno") { page = 2 }
                    .tint(Color.fitRed)
            }
        } else {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(store.active) { item in
                        let color = phaseColor(item.phase)
                        VStack(spacing: 4) {
                            ZStack {
                                ActivityRings(rings: [.init(progress: item.progress, color: color)], lineWidth: 10)
                                VStack(spacing: 0) {
                                    Text(clock(item.remaining))
                                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    Text(item.isPaused ? "En pausa" : item.phaseLabel)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(color)
                                        // "Descanso corto" no cabe entero dentro del anillo.
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: 76)
                                }
                            }
                            .frame(width: 108, height: 108)
                            Text(item.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                                HStack(spacing: 14) {
                                    RoundControl(systemName: item.isPaused ? "play.fill" : "pause.fill", color: .yellow) {
                                        Task { await store.togglePause(item) }
                                    }
                                    RoundControl(systemName: "stop.fill", color: .fitRed) {
                                        Task { await store.stop(item) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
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

private struct AlarmView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.fitRed.opacity(0.25), lineWidth: 8)
                Image(systemName: "alarm.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.fitRed)
            }
            .frame(width: 56, height: 56)
            if let alarma = store.nextAlarma {
                Text(alarma.name).font(.headline).lineLimit(1)
                Text(alarma.time)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.fitRed)
                    .monospacedDigit()
            } else {
                Text("Sin alarmas próximas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let error = store.errorMessage {
                Text(error).font(.caption2).foregroundStyle(Color.fitRed)
            }
        }
    }
}

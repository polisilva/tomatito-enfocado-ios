//
//  WatchStore.swift
//  TomatitoWatch
//
//  Estado del reloj: pomodoros guardados, los que están en marcha y la próxima
//  alarma. El servidor es la fuente de verdad; el reloj cuenta en local entre
//  actualizaciones y, como la web, es quien pide la fase siguiente al llegar a
//  cero (el servidor no cambia de fase solo).
//

import Foundation
import UserNotifications
import WatchConnectivity
import WatchKit

struct WatchActive: Identifiable {
    let timerId: Int
    let pomodoroId: Int
    var name: String
    var phase: String
    var phaseLabel: String
    var remaining: Int
    var duration: Int
    var isPaused: Bool
    var cycle: Int
    var cyclesTotal: Int
    var autoStart: Bool
    var pauseOnEnd: Bool
    /// La fase llegó a cero y espera el toque en "¿Empezar Descanso?" / "¿Volver al Trabajo?".
    var awaitingAdvance = false
    /// El fin de esta fase ya se avisó y se atendió.
    var endHandled = false
    var id: Int { timerId }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return Double(remaining) / Double(duration)
    }

    /// Misma regla que la web (handlePhaseEnd): entre trabajo y descanso manda
    /// auto_start; al terminar el descanso largo, pause_on_end.
    var advancesByItself: Bool {
        phase == "long_break" ? !pauseOnEnd : autoStart
    }

    /// Fase que viene después de esta (para el color del botón).
    var nextPhase: String {
        switch phase {
        case "work": return cycle + 1 >= cyclesTotal ? "long_break" : "short_break"
        default: return "work"
        }
    }
}

extension WatchActive {
    init(status: ActivePomodoroStatus) {
        self.init(
            timerId: status.timerId, pomodoroId: status.pomodoroId, name: status.name,
            phase: status.phase, phaseLabel: status.phaseLabel, remaining: status.remaining,
            duration: status.duration, isPaused: status.state == "paused",
            cycle: status.cycle, cyclesTotal: max(1, status.cyclesTotal),
            autoStart: status.autoStart != 0, pauseOnEnd: status.pauseOnEnd != 0
        )
    }
}

@MainActor
final class WatchStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published var isLoggedIn = false
    @Published var pomodoros: [Pomodoro] = []
    @Published var active: [WatchActive] = []
    @Published var nextAlarma: UpcomingAlarma?
    @Published var todayMinutes = 0
    /// Meta diaria de foco (min): la de Ajustes del iPhone, que llega con la
    /// sesión. Mismo valor por defecto que en el iPhone (InicioPrefs).
    @Published var goalMinutes = 100
    @Published var errorMessage: String?
    @Published var isLoading = false

    /// Misma clave que la meta del iPhone (InicioPrefs.metaKey).
    private static let goalKey = "metaFocoMinutos"

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private var client: APIClient?
    private var ticker: Timer?
    private var lastSync = Date.distantPast
    /// Evita pedir dos veces la fase siguiente del mismo pomodoro.
    private var advancing: Set<Int> = []

    override init() {
        super.init()
        let savedGoal = UserDefaults.standard.integer(forKey: Self.goalKey)
        if savedGoal > 0 { goalMinutes = savedGoal }
        if let saved = KeychainHelper.load() {
            client = APIClient(baseURL: saved.baseURL, username: saved.username, appPassword: saved.appPassword)
            isLoggedIn = true
        }
        #if DEBUG
        // Solo simulador: allí el iPhone no ve el app del reloj como "instalado" y no
        // puede mandar la sesión; se usa la misma clave de desarrollo que el iPhone.
        if !isLoggedIn, !DevCredentials.username.isEmpty, !DevCredentials.appPassword.isEmpty {
            client = APIClient(baseURL: DevCredentials.baseURL, username: DevCredentials.username, appPassword: DevCredentials.appPassword)
            isLoggedIn = true
        }
        #endif
        // Aviso de fin de fase cuando la app no está en pantalla.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
        startTicker()
        Task {
            await refresh()
            #if DEBUG
            // Solo desarrollo: `-autostart` inicia el primer pomodoro para ver la pantalla
            // "Ahora"; `-autostart Nombre` inicia ese (uno de 1 min sirve para probar el fin de fase).
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-autostart"), active.isEmpty {
                let name = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1] : nil
                let chosen = name.flatMap { name in pomodoros.first { $0.name == name } } ?? pomodoros.first
                if let chosen { await start(chosen) }
            }
            #endif
        }
    }

    // MARK: - Sesión (llega desde el iPhone)

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.apply(context) }
    }

    private func apply(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        if let goal = context[Self.goalKey] as? Int, goal > 0 {
            goalMinutes = goal
            UserDefaults.standard.set(goal, forKey: Self.goalKey)
        }
        if let baseURL = context["baseURL"] as? String,
           let username = context["username"] as? String,
           let password = context["appPassword"] as? String,
           !username.isEmpty, !password.isEmpty {
            KeychainHelper.save(username: username, appPassword: password, baseURL: baseURL)
            client = APIClient(baseURL: baseURL, username: username, appPassword: password)
            isLoggedIn = true
            Task { await refresh() }
        } else {
            // El iPhone cerró sesión.
            KeychainHelper.clear()
            client = nil
            isLoggedIn = false
            pomodoros = []
            active = []
            nextAlarma = nil
            syncNotifications()
        }
    }

    // MARK: - Datos

    func refresh() async {
        guard let client else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        do {
            async let pomodorosRequest: [Pomodoro] = client.request("pomodoros")
            async let activeRequest: [ActivePomodoroStatus] = client.request("pomodoros/active")
            async let alarmasRequest: [UpcomingAlarma]? = try? await client.request("alarmas/upcoming")
            let day = Self.isoDay.string(from: Date())
            async let todayRequest: HistorialPage? = try? await client.requestFull("history-sesiones?date_from=\(day)&date_to=\(day)&per_page=1")
            pomodoros = try await pomodorosRequest
            let status = try await activeRequest
            let previous = Dictionary(active.map { ($0.timerId, $0) }, uniquingKeysWith: { first, _ in first })
            active = status.map { status in
                var item = WatchActive(status: status)
                // Mientras la fase siga en cero se conserva lo ya hecho con ella
                // (aviso, espera del toque), para no repetirlo en cada actualización.
                if let old = previous[item.timerId], old.phase == item.phase, item.remaining == 0 {
                    item.awaitingAdvance = old.awaitingAdvance
                    item.endHandled = old.endHandled
                }
                return item
            }
            nextAlarma = await alarmasRequest?.first
            if let today = await todayRequest {
                todayMinutes = today.summary.minutos
            }
            lastSync = Date()
            syncNotifications()
        } catch {
            errorMessage = error.localizedDescription
            NSLog("TomatitoWatch refresh error: \(error.localizedDescription)")
        }
    }

    private func startTicker() {
        // El Timer corre en el hilo principal; MainActor.assumeIsolated evita
        // capturar `self` dentro de un Task concurrente.
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        for index in active.indices where !active[index].isPaused && active[index].remaining > 0 {
            active[index].remaining -= 1
        }
        for item in active where item.remaining == 0 && !item.isPaused && !item.endHandled {
            phaseEnded(item)
        }
        // Cada 15 s se corrige con el servidor (fase nueva, parado desde otro lado…).
        if Date().timeIntervalSince(lastSync) > 15 {
            lastSync = Date()
            Task { await refresh() }
        }
    }

    /// Fin de fase, como en la web: vibra y, si el pomodoro avanza solo, pide la
    /// fase siguiente; si no, deja el botón para que el usuario decida.
    private func phaseEnded(_ item: WatchActive) {
        guard let index = active.firstIndex(where: { $0.timerId == item.timerId }) else { return }
        active[index].endHandled = true
        WKInterfaceDevice.current().play(.notification)
        if item.advancesByItself {
            Task { await advancePhase(item) }
        } else {
            active[index].awaitingAdvance = true
        }
    }

    // MARK: - Acciones

    func start(_ pomodoro: Pomodoro) async {
        guard let client else { return }
        struct StartResult: Decodable {
            @FlexibleInt var timerId: Int
            var phase: String
            @FlexibleInt var duration: Int
        }
        // Se muestra al instante con lo que responde /start; la lista completa
        // se corrige en segundo plano.
        if let result: StartResult = try? await client.request("pomodoros/\(pomodoro.id)/start", method: "POST") {
            let label = result.phase == "work" ? "Trabajo" : result.phase
            active.insert(WatchActive(
                timerId: result.timerId, pomodoroId: pomodoro.id, name: pomodoro.name,
                phase: result.phase, phaseLabel: label, remaining: result.duration, duration: result.duration,
                isPaused: false, cycle: 0, cyclesTotal: max(1, pomodoro.cycles),
                autoStart: pomodoro.autoStart != 0, pauseOnEnd: pomodoro.pauseOnEnd != 0
            ), at: 0)
            syncNotifications()
        }
        Task { await refresh() }
    }

    func stop(_ item: WatchActive) async {
        guard let client else { return }
        active.removeAll { $0.timerId == item.timerId }
        syncNotifications()
        _ = try? await client.requestRaw("pomodoros/\(item.pomodoroId)/stop", method: "POST")
        await refresh()
    }

    func togglePause(_ item: WatchActive) async {
        guard let client else { return }
        let path = item.isPaused ? "resume" : "pause"
        _ = try? await client.requestRaw("pomodoros/\(item.pomodoroId)/\(path)", method: "POST")
        await refresh()
    }

    /// Pide la fase siguiente o, si era la última, completa el pomodoro (como
    /// runAdvancePhase() y completePomodoro() en la web).
    func advancePhase(_ item: WatchActive) async {
        guard let client, advancing.insert(item.timerId).inserted else { return }
        defer { advancing.remove(item.timerId) }

        // El servidor no impide avanzar dos veces: si la web o el iPhone ya
        // cambiaron de fase, se toma su estado en vez de saltarse una fase.
        if let status: [ActivePomodoroStatus] = try? await client.request("pomodoros/active") {
            let current = status.first { $0.timerId == item.timerId }
            if current == nil || current?.phase != item.phase || (current?.remaining ?? 0) > 0 {
                await refresh()
                return
            }
        }

        struct AdvanceResult: Decodable {
            var isFinal: Bool
            var phase: String?
            var phaseLabel: String?
            @FlexibleOptionalInt var duration: Int?
            @FlexibleOptionalInt var cycle: Int?
            @FlexibleOptionalInt var cyclesTotal: Int?
        }
        do {
            let result: AdvanceResult = try await client.request("pomodoros/\(item.pomodoroId)/advance-phase", method: "POST")
            if result.isFinal {
                _ = try? await client.requestRaw("complete?timer_id=\(item.timerId)", method: "POST")
                active.removeAll { $0.timerId == item.timerId }
                WKInterfaceDevice.current().play(.success)
            } else if let index = active.firstIndex(where: { $0.timerId == item.timerId }) {
                active[index].phase = result.phase ?? active[index].phase
                active[index].phaseLabel = result.phaseLabel ?? active[index].phaseLabel
                active[index].duration = result.duration ?? active[index].duration
                active[index].remaining = result.duration ?? 0
                active[index].cycle = result.cycle ?? active[index].cycle
                active[index].cyclesTotal = result.cyclesTotal.map { max(1, $0) } ?? active[index].cyclesTotal
                active[index].isPaused = false
                active[index].awaitingAdvance = false
                active[index].endHandled = false
            }
            syncNotifications()
        } catch {
            // Sin conexión, por ejemplo: queda el botón para intentarlo a mano.
            if let index = active.firstIndex(where: { $0.timerId == item.timerId }) {
                active[index].awaitingAdvance = true
            }
            NSLog("TomatitoWatch advance-phase error: \(error.localizedDescription)")
        }
        await refresh()
    }

    // MARK: - Avisos

    /// Programa el aviso de fin de fase de cada pomodoro en marcha, para cuando
    /// la app no está en pantalla (con la app abierta ya vibra el reloj). Mismo
    /// identificador y mismos textos que el iPhone.
    private func syncNotifications() {
        let center = UNUserNotificationCenter.current()
        let running = active.filter { !$0.isPaused && $0.remaining > 0 }
        let runningIds = Set(running.map { "pomodoro-\($0.timerId)" })

        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix("pomodoro-") && !runningIds.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        // Con el mismo identificador, el aviso nuevo sustituye al anterior.
        for item in running {
            let content = UNMutableNotificationContent()
            content.title = "🍅 \(item.name)"
            content.body = notificationBody(item)
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(item.remaining), repeats: false)
            center.add(UNNotificationRequest(identifier: "pomodoro-\(item.timerId)", content: content, trigger: trigger))
        }
    }

    private func notificationBody(_ item: WatchActive) -> String {
        switch item.phase {
        case "work":
            guard let pomodoro = pomodoros.first(where: { $0.id == item.pomodoroId }) else { return "¡Trabajo terminado!" }
            let isLong = item.nextPhase == "long_break"
            let minutes = isLong ? pomodoro.longBreak : pomodoro.shortBreak
            return "¡Trabajo terminado! Siguiente: \(minutes) min \(isLong ? "descanso largo" : "descanso corto")"
        case "short_break":
            return "Descanso terminado. ¡Vuelve al trabajo!"
        default:
            return "Descanso largo terminado."
        }
    }
}

//
//  Models.swift
//  TomatitoEnfocado
//
//  Todos los modelos de datos (Decodable) que representan las respuestas
//  de la API, más los property wrappers auxiliares para decodificarlos.
//

import Foundation

/// Decodifica um Int mesmo que o JSON venha como string ("25") — o wpdb
/// às vezes devolve números como texto, então isto evita crashes de decode.
@propertyWrapper
struct FlexibleInt: Decodable {
    var wrappedValue: Int

    init(wrappedValue: Int) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            wrappedValue = intVal
        } else if let strVal = try? container.decode(String.self), let parsed = Int(strVal) {
            wrappedValue = parsed
        } else {
            wrappedValue = 0
        }
    }
}

@propertyWrapper
struct FlexibleOptionalInt: Decodable {
    var wrappedValue: Int?

    init(wrappedValue: Int?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            wrappedValue = nil
        } else if let intVal = try? container.decode(Int.self) {
            wrappedValue = intVal
        } else if let strVal = try? container.decode(String.self) {
            wrappedValue = Int(strVal)
        } else {
            wrappedValue = nil
        }
    }
}

extension KeyedDecodingContainer {
    /// Con un property wrapper la clave es obligatoria aunque el valor sea
    /// opcional: sin esto, una respuesta que omite el campo (p.ej.
    /// advance-phase cuando is_final=true no manda duration/cycle) falla con
    /// "The data couldn't be read because it is missing".
    func decode(_ type: FlexibleOptionalInt.Type, forKey key: Key) throws -> FlexibleOptionalInt {
        try decodeIfPresent(type, forKey: key) ?? FlexibleOptionalInt(wrappedValue: nil)
    }
}

// MARK: - Pomodoros

struct Pomodoro: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    @FlexibleInt var work: Int
    @FlexibleInt var shortBreak: Int
    @FlexibleInt var longBreak: Int
    @FlexibleInt var cycles: Int
    @FlexibleOptionalInt var repetitions: Int?
    // El GET /pomodoros hace SELECT * — estos campos ya vienen en la respuesta,
    // solo faltaba decodificarlos para poder precargar el formulario al editar.
    @FlexibleInt var autoStart: Int = 1
    @FlexibleInt var pauseOnEnd: Int = 0
    @FlexibleInt var vibration: Int = 1
    var sound: String?
    var durationLabel: String?
    var lastUsedLabel: String?
    var lastUsedAt: String?
}

/// Estado real de un pomodoro en marcha, tal como lo ve el servidor
/// (GET /pomodoros/active). Se usa para "escuchar estado" y corregir
/// cualquier desvío del contador local — el servidor es la fuente de verdad.
struct ActivePomodoroStatus: Decodable {
    @FlexibleInt var timerId: Int
    @FlexibleInt var pomodoroId: Int
    var name: String
    @FlexibleInt var remaining: Int
    @FlexibleInt var duration: Int
    var state: String
    var phase: String
    var phaseLabel: String
    @FlexibleInt var cycle: Int
    @FlexibleInt var cyclesTotal: Int
    // El servidor puede no mandar los minutos de cada fase en /pomodoros/active.
    @FlexibleOptionalInt var work: Int?
    @FlexibleOptionalInt var shortBreak: Int?
    @FlexibleOptionalInt var longBreak: Int?
    @FlexibleInt var autoStart: Int = 1
    @FlexibleInt var pauseOnEnd: Int = 0
}

/// Un pomodoro en marcha, tal como lo ve el móvil. Ahora es un elemento de
/// lista (no un único activo global) porque, igual que en la web, pueden
/// correr varios pomodoros distintos al mismo tiempo — "20260914": la regla
/// vieja de "solo uno a la vez" quedó obsoleta cuando la web pasó a permitir
/// varios en paralelo.
struct ActivePomodoroItem: Identifiable {
    let timerId: Int
    let pomodoroId: Int
    var name: String
    var phase: String
    var totalSeconds: Int
    var secondsLeft: Int
    var isPaused: Bool
    var cycle: Int
    var cyclesTotal: Int
    var workMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var sound: String?
    /// Si el pomodoro tiene auto_start=1 y pause_on_end=0, la fase avanza
    /// sola al llegar a cero (igual que en la web) — si no, hay que tocar
    /// "Avanzar fase" a mano.
    var autoStart: Bool = false
    var pauseOnEnd: Bool = true
    var isFinished: Bool = false
    /// Evita repetir el sonido en cada tick mientras el usuario no toca
    /// "Avanzar fase" — se reinicia cada vez que empieza una fase nueva.
    var hasPlayedFinishSound: Bool = false
    var id: Int { timerId }

    var phaseLabel: String {
        switch phase {
        case "work": return "Trabajo"
        case "short_break": return "Descanso corto"
        case "long_break": return "Descanso largo"
        default: return phase
        }
    }

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(secondsLeft) / Double(totalSeconds)
    }

    var cycleLabel: String {
        "\(min(cycle + 1, cyclesTotal))/\(cyclesTotal)"
    }

    var nextPhaseText: String {
        switch phase {
        case "work":
            let isLastCycle = cycle + 1 >= cyclesTotal
            let minutes = isLastCycle ? longBreakMinutes : shortBreakMinutes
            let label = isLastCycle ? "descanso largo" : "descanso corto"
            return "Siguiente: \(minutes) min \(label)"
        case "short_break":
            return "Siguiente: \(workMinutes) min trabajo"
        case "long_break":
            return "Siguiente: nueva repetición (\(workMinutes) min trabajo)"
        default:
            return ""
        }
    }
}

// MARK: - Historial

/// Una sesión del historial (GET /history-sesiones) — pomodoros/temporizadores
/// ya terminados, cancelados o pausados. Mismo endpoint que usa la tabla de
/// historial en el dashboard web; sin parámetros de fecha, el servidor
/// devuelve las de hoy.
struct SesionHistorial: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    @FlexibleInt var duration: Int
    var state: String
    var startedAt: String
    var proyectoName: String?
    var tipoName: String?
    var dispositivoName: String?

    var stateLabel: String {
        switch state {
        case "completed": return "Completado"
        case "cancelled": return "Cancelado"
        case "paused": return "Pausado"
        default: return state.capitalized
        }
    }

    /// Igual que la web: Math.round(duration / 60).
    var durationLabel: String {
        "\(max(0, duration + 30) / 60) min"
    }

    /// "Proyecto · Tipo", si la sesión los tiene (la web los añade al nombre).
    var detailLabel: String? {
        let parts = [proyectoName, tipoName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // "started_at" viene como "YYYY-MM-DD HH:MM:SS" (post_date de WP, ya en
    // hora local del sitio) — se parte como texto para no desplazar husos.
    var timeLabel: String {
        let parts = startedAt.split(separator: " ")
        guard parts.count == 2 else { return startedAt }
        return String(parts[1].prefix(5))
    }

    var dateLabel: String {
        let day = (startedAt.split(separator: " ").first ?? "").split(separator: "-")
        guard day.count == 3 else { return startedAt }
        return "\(day[2])/\(day[1])"
    }
}

struct HistorialResumen: Decodable {
    @FlexibleInt var completadas: Int
    @FlexibleInt var minutos: Int
}

struct HistorialPaginacion: Decodable {
    @FlexibleInt var page: Int
    @FlexibleInt var perPage: Int
    @FlexibleInt var total: Int
    @FlexibleInt var totalPages: Int
}

/// Respuesta completa de GET /history-sesiones: además de "data" trae el
/// resumen del período y la paginación, así que no pasa por APIEnvelope.
struct HistorialPage: Decodable {
    var data: [SesionHistorial]
    var summary: HistorialResumen
    var pagination: HistorialPaginacion
}

// MARK: - Cuenta

/// Datos de la cabecera de "Mi cuenta": email real + estado de conexión con
/// Omkrom (especificación "13. Móvil" — GET /mi-cuenta).
struct CuentaInfo: Decodable {
    var email: String
    var displayName: String
    var avatarURL: String?
    var omkromConnected: Bool
    var omkromStatusLabel: String

    // "avatar_url" con .convertFromSnakeCase da "avatarUrl" (solo la U va en
    // mayúscula), no "avatarURL" — sin esta CodingKeys explícita, la clave
    // nunca coincide y el campo queda silenciosamente en nil.
    enum CodingKeys: String, CodingKey {
        case email, displayName, omkromConnected, omkromStatusLabel
        case avatarURL = "avatarUrl"
    }
}

/// Un límite de la licencia Omkrom: puede venir como número, como el texto
/// "Ilimitados", o no venir (null) si Omkrom no informó esa cuota.
enum LimitValue: Decodable {
    case number(Int)
    case unlimited
    case unknown

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .unknown
        } else if let intVal = try? container.decode(Int.self) {
            self = .number(intVal)
        } else if let strVal = try? container.decode(String.self) {
            self = strVal.lowercased().contains("ilimit") ? .unlimited : .unknown
        } else {
            self = .unknown
        }
    }

    var label: String {
        switch self {
        case .number(let n): return "\(n)"
        case .unlimited: return "Ilimitados"
        case .unknown: return "—"
        }
    }
}

/// Pantalla "Mi perfil": datos de cuenta + plan Omkrom (GET /mi-perfil).
struct PerfilInfo: Decodable {
    var email: String
    var displayName: String
    var avatarURL: String?
    var plan: String
    var status: String
    var licenseKey: String
    var expires: String
    var pomodorosLimit: LimitValue
    var temporizadoresLimit: LimitValue
    var alarmasLimit: LimitValue

    // Mismo caso que CuentaInfo: "avatar_url" -> convertFromSnakeCase -> "avatarUrl".
    enum CodingKeys: String, CodingKey {
        case email, displayName, plan, status, licenseKey, expires
        case pomodorosLimit, temporizadoresLimit, alarmasLimit
        case avatarURL = "avatarUrl"
    }
}

/// Una Application Password existente (GET /wp-json/wp/v2/users/me/application-passwords).
/// WordPress devuelve "created"/"last_used" como fecha ISO8601 (no timestamp).
struct ApplicationPasswordInfo: Decodable, Identifiable {
    var uuid: String
    var name: String
    var created: String?
    var lastUsed: String?
    var id: String { uuid }
}

/// Respuesta al crear una Application Password nueva — la contraseña en
/// texto plano solo se devuelve esta vez; WordPress no la vuelve a mostrar.
struct CreatedApplicationPassword: Decodable, Identifiable {
    var uuid: String
    var name: String
    var password: String
    var id: String { uuid }
}

// MARK: - Ajustes

/// Preferencias del usuario guardadas en el servidor (GET/POST /ajustes) —
/// las mismas que edita la página "Ajustes" de la web.
struct AjustesInfo: Decodable {
    var idioma: String
    var hora: String
    var tema: String
    var notificaciones: String
    var sonidoPomodoro: String
    var sonidoTemporizador: String
    var sonidoAlarma: String
}

// MARK: - Alarmas

/// La siguiente vez que suena una alarma, para "Próximas alarmas".
struct UpcomingAlarma: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    var time: String
    var sound: String?
    /// "Hoy", "Mañana", "Lunes"… o la fecha.
    var dayLabel: String?
}

/// GET /alarmas/upcoming: `data` son las de hoy (las que hay que hacer sonar) y
/// `proximas`, las 3 siguientes de cualquier día, para mostrarlas.
struct UpcomingAlarmas: Decodable {
    var data: [UpcomingAlarma]?
    var proximas: [UpcomingAlarma]?
}

struct Alarma: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    var time: String // "HH:MM:SS"
    @FlexibleInt var isActive: Int
    var repeatMode: String
    var startDate: String?
    var endDate: String?
    @FlexibleOptionalInt var reminderMinutes: Int?
    var sound: String?
    @FlexibleInt var mon: Int
    @FlexibleInt var tue: Int
    @FlexibleInt var wed: Int
    @FlexibleInt var thu: Int
    @FlexibleInt var fri: Int
    @FlexibleInt var sat: Int
    @FlexibleInt var sun: Int
    var timeLabel: String?
    var repeatLabel: String?

    var isOn: Bool { isActive != 0 }
}

// MARK: - Temporizadores

struct Temporizador: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    @FlexibleInt var duration: Int
    var sound: String?
    var durationLabel: String?
    var lastUsedLabel: String?
}

/// Una instancia en marcha de un temporizador. A diferencia de los pomodoros,
/// varios pueden coexistir — por eso este estado es una lista, no un único
/// pomodoro activo.
struct ActiveTemporizadorItem: Identifiable {
    let timerId: Int
    let name: String
    var secondsLeft: Int
    var isPaused: Bool
    var sound: String?
    /// Evita repetir el sonido en cada tick una vez que llegó a 00:00.
    var hasPlayedFinishSound: Bool = false
    var id: Int { timerId }
}

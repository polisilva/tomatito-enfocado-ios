//
//  AlarmaFormView.swift
//  TomatitoEnfocado
//
//  Formulario "Nueva alarma" / "Editar alarma" (sheet desde AlarmasView).
//

import SwiftUI

struct AlarmaFormView: View {
    @EnvironmentObject var session: SessionStore
    @Environment(\.dismiss) private var dismiss

    var existing: Alarma?
    var onSaved: () -> Void

    @State private var name: String = ""
    @State private var time: Date = Date()
    @State private var repeatMode: String = "none"
    @State private var days: Set<String> = []
    @State private var sound: String = "default"
    @State private var reminderMinutes: Int = 5
    @State private var hasStartDate = false
    @State private var startDate = Date()
    @State private var hasEndDate = false
    @State private var endDate = Date()
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var aviso: String?

    private let repeatOptions: [(key: String, label: String)] = [
        ("none", "Sin repetición"),
        ("daily", "Diariamente"),
        ("weekdays", "Lunes a Viernes"),
        ("custom", "Personalizado"),
    ]

    // El picker de alarmas en la web también ofrece "peeeem" (Alarma
    // insistente), pero el endpoint de guardado (18-tomatito-api-alarmas.php)
    // valida el sonido contra una lista que no la incluye — mandarla haría
    // que el servidor la descarte en silencio y guarde "default" sin avisar.
    // Se deja afuera acá para no ofrecer una opción que no persiste de verdad.
    private let soundOptions: [(key: String, label: String)] = [
        ("default", "Predeterminado"),
        ("clasico", "Clásico"),
        ("campana", "Campana"),
        ("digital", "Digital"),
        ("suave", "Suave"),
        ("vibracion", "Solo vibración"),
        ("silent", "Silencio"),
    ]

    // Mismas opciones que "Recordar cada" en la web.
    private let reminderOptions = [5, 10, 15, 20, 30, 60]

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private let dayOptions: [(key: String, label: String)] = [
        ("mon", "L"), ("tue", "M"), ("wed", "X"), ("thu", "J"),
        ("fri", "V"), ("sat", "S"), ("sun", "D"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") {
                    TextField("Ej: Despertador", text: $name)
                }

                Section("Hora") {
                    DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                }

                Section("Repetición") {
                    Picker("Repetición", selection: $repeatMode) {
                        ForEach(repeatOptions, id: \.key) { option in
                            Text(option.label).tag(option.key)
                        }
                    }
                    .pickerStyle(.segmented)

                    if repeatMode == "custom" {
                        HStack {
                            ForEach(dayOptions, id: \.key) { day in
                                Button {
                                    if days.contains(day.key) {
                                        days.remove(day.key)
                                    } else {
                                        days.insert(day.key)
                                    }
                                } label: {
                                    Text(day.label)
                                        .frame(width: 32, height: 32)
                                        .background(days.contains(day.key) ? Color.red : Color.gray.opacity(0.15))
                                        .foregroundStyle(days.contains(day.key) ? .white : .primary)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    Picker("Recordar cada", selection: $reminderMinutes) {
                        ForEach(reminderOptions, id: \.self) { Text("\($0) minutos").tag($0) }
                    }
                } header: {
                    Text("Recordatorio")
                } footer: {
                    Text("Mientras no la detengas, la alarma se repite con este intervalo.")
                }

                Section {
                    Toggle("Fecha de inicio", isOn: $hasStartDate.animation())
                    if hasStartDate {
                        DatePicker("Desde", selection: $startDate, displayedComponents: .date)
                    }
                    Toggle("Fecha límite", isOn: $hasEndDate.animation())
                    if hasEndDate {
                        DatePicker("Hasta", selection: $endDate, in: (hasStartDate ? startDate : .distantPast)..., displayedComponents: .date)
                    }
                } header: {
                    Text("Vigencia")
                } footer: {
                    Text("Opcional: la alarma solo suena dentro de este período.")
                }

                Section("Sonido") {
                    Picker("Sonido", selection: $sound) {
                        ForEach(soundOptions, id: \.key) { option in
                            Text(option.label).tag(option.key)
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }
            .navigationTitle(existing == nil ? "Nueva alarma" : "Editar alarma")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if name.trimmingCharacters(in: .whitespaces).isEmpty {
                            aviso = "Escribe un nombre para tu alarma."
                        } else {
                            Task { await save() }
                        }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Guardar")
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .onAppear { populateFromExisting() }
        .avisoGuardar($aviso)
    }

    private func populateFromExisting() {
        guard let existing else { return }
        name = existing.name
        repeatMode = existing.repeatMode
        sound = existing.sound ?? "default"
        reminderMinutes = reminderOptions.contains(existing.reminderMinutes ?? 5) ? (existing.reminderMinutes ?? 5) : 5
        if let d = existing.startDate.flatMap({ Self.isoDay.date(from: $0) }) {
            hasStartDate = true
            startDate = d
        }
        if let d = existing.endDate.flatMap({ Self.isoDay.date(from: $0) }) {
            hasEndDate = true
            endDate = d
        }
        days = Set(dayOptions.map(\.key).filter { key in
            switch key {
            case "mon": return existing.mon != 0
            case "tue": return existing.tue != 0
            case "wed": return existing.wed != 0
            case "thu": return existing.thu != 0
            case "fri": return existing.fri != 0
            case "sat": return existing.sat != 0
            case "sun": return existing.sun != 0
            default: return false
            }
        })
        let parts = existing.time.split(separator: ":")
        if parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) {
            var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            components.hour = hour
            components.minute = minute
            time = Calendar.current.date(from: components) ?? Date()
        }
    }

    private func save() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }

        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        let timeString = String(format: "%02d:%02d:00", components.hour ?? 0, components.minute ?? 0)

        var body: [String: Any] = [
            "name": name,
            "time": timeString,
            "repeat_mode": repeatMode,
            "is_active": existing?.isActive ?? 1,
            "sound": sound,
            "reminder_minutes": reminderMinutes,
            // Cadena vacía = sin límite (el servidor la guarda como NULL).
            "start_date": hasStartDate ? Self.isoDay.string(from: startDate) : "",
            "end_date": hasEndDate ? Self.isoDay.string(from: endDate) : "",
        ]
        for day in dayOptions {
            body[day.key] = days.contains(day.key) ? 1 : 0
        }

        do {
            if let existing {
                let _: Alarma = try await session.client.request(
                    "alarmas/\(existing.id)", method: "PUT", body: body
                )
            } else {
                let _: Alarma = try await session.client.request(
                    "alarmas", method: "POST", body: body
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

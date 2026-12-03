//
//  CreatePomodoroView.swift
//  TomatitoEnfocado
//
//  Formulario "Nuevo pomodoro" (abierto como sheet desde MiCuentaView).
//

import SwiftUI

extension View {
    /// Aviso que explica por qué no se puede guardar un formulario.
    /// Lo comparten pomodoros, alarmas y temporizadores.
    func avisoGuardar(_ aviso: Binding<String?>) -> some View {
        alert(
            "No se puede guardar",
            isPresented: Binding(get: { aviso.wrappedValue != nil }, set: { if !$0 { aviso.wrappedValue = nil } })
        ) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text(aviso.wrappedValue ?? "")
        }
    }
}

private extension View {
    /// Caja redondeada gris clara para cada campo — mismo lenguaje visual
    /// que el mockup de referencia, en vez del Form nativo del sistema.
    func cardFieldStyle() -> some View {
        self.padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// Campo numérico editable (se puede tocar y escribir) + Stepper nativo de iOS (− / +).
/// Mantiene su propio texto para no sufrir el problema de SwiftUI donde un
/// TextField(value:formatter:) se queda en blanco mientras se está borrando.
private struct MinutesField: View {
    var icon: String? = nil
    var label: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...600

    @State private var text: String = ""

    var body: some View {
        HStack {
            if let icon {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
            Text(label)
            Spacer()
            TextField("", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 40)
                .onChange(of: text) { _, newValue in
                    // Filtra cualquier carácter que no sea dígito — el teclado
                    // numérico ya bloquea letras en un dispositivo real, pero un
                    // teclado físico (ej. en el Simulador) puede escribir cualquier
                    // cosa, así que también se sanea aquí.
                    let digitsOnly = newValue.filter(\.isNumber)
                    if digitsOnly != newValue {
                        text = digitsOnly
                        return
                    }
                    if let parsed = Int(digitsOnly), range.contains(parsed) {
                        value = parsed
                    }
                }
            Text("min").foregroundStyle(.secondary)
            Stepper("", value: $value, in: range)
                .labelsHidden()
        }
        .onAppear { text = String(value) }
        .onChange(of: value) { _, newValue in
            if text != String(newValue) { text = String(newValue) }
        }
    }
}

/// Checkbox cuadrado, como en el mockup — en vez del Toggle/switch nativo.
private struct CheckboxRow: View {
    var label: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isOn ? .red : .secondary)
                Text(label).foregroundStyle(.primary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

struct CreatePomodoroView: View {
    @EnvironmentObject var session: SessionStore
    @Environment(\.dismiss) private var dismiss

    /// Si viene un pomodoro existente, el formulario edita (PUT) en vez de
    /// crear (POST) — especificación "Crear / Editar Pomodoro".
    var existing: Pomodoro? = nil
    var pomodoros: [Pomodoro] = []
    var onCreated: () -> Void
    /// Tocar un resultado de la búsqueda inicia ese pomodoro directamente —
    /// mismo comportamiento que el ▶ en "Mi cuenta" — y cierra esta hoja.
    var onStart: ((Pomodoro) -> Void)? = nil
    /// Si es true, el pomodoro recién creado se inicia solo ("Guardar y lanzar" de la web).
    var startAfterCreate = false

    @State private var searchText: String = ""
    @State private var name: String = ""
    @State private var work: Int = 25
    @State private var shortBreak: Int = 5
    @State private var longBreak: Int = 15
    @State private var cycles: Int = 4
    @State private var repetitionsText: String = ""
    @State private var showingAdvanced = false
    // Mismo default que usa el backend cuando estos campos no se mandan
    // (11-tomatito-api-pomodoros.php: auto_start ?? 1, pause_on_end ?? 0) —
    // que la fase avance sola es lo esperado, no la excepción.
    @State private var autoStart = true
    @State private var pauseOnEnd = false
    @State private var sound: String = "default"
    @State private var vibration = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var aviso: String?

    /// Repeticiones como número para el Stepper: 0 = en bucle (texto vacío).
    private var repetitionsValue: Binding<Int> {
        Binding(
            get: { Int(repetitionsText.trimmingCharacters(in: .whitespaces)) ?? 0 },
            set: { repetitionsText = $0 > 0 ? String($0) : "" }
        )
    }

    private func populateFromExisting() {
        guard let existing else { return }
        name = existing.name
        work = existing.work
        shortBreak = existing.shortBreak
        longBreak = existing.longBreak
        cycles = existing.cycles
        repetitionsText = existing.repetitions.map(String.init) ?? ""
        autoStart = existing.autoStart != 0
        pauseOnEnd = existing.pauseOnEnd != 0
        sound = existing.sound ?? "default"
        vibration = existing.vibration != 0
    }

    private let soundOptions: [(key: String, label: String)] = [
        ("default", "Predeterminado (según Ajustes)"),
        ("clasico", "Clásico"),
        ("campana", "Campana"),
        ("digital", "Digital"),
        ("suave", "Suave"),
        ("vibracion", "Solo vibración"),
        ("silent", "Silencioso"),
    ]

    private var filteredPomodoros: [Pomodoro] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        return pomodoros.filter { $0.name.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if existing == nil {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Buscar entre tus pomodoros guardados...", text: $searchText)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .cardFieldStyle()

                        if !filteredPomodoros.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(filteredPomodoros.enumerated()), id: \.element.id) { index, pomodoro in
                                    if index > 0 { Divider().padding(.leading) }
                                    Button {
                                        onStart?(pomodoro)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(pomodoro.name).font(.subheadline.weight(.medium))
                                                Text("\(pomodoro.work) / \(pomodoro.shortBreak) / \(pomodoro.longBreak) min")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "play.circle.fill")
                                                .foregroundStyle(.red)
                                        }
                                        .padding(12)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(onStart == nil)
                                }
                            }
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    Text(existing == nil ? "Crear pomodoro" : "Editar pomodoro")
                        .font(.title3.bold())

                    TextField("Ej: Estudio, Trabajo...", text: $name)
                        .cardFieldStyle()

                    MinutesField(icon: "clock", label: "Trabajo", value: $work, range: 1...180)
                        .cardFieldStyle()
                    MinutesField(icon: "clock", label: "Descanso corto", value: $shortBreak, range: 1...60)
                        .cardFieldStyle()

                    VStack(alignment: .leading, spacing: 16) {
                        Stepper(value: $cycles, in: 1...12) {
                            Text("Cada \(cycles) ciclos → Descanso largo")
                        }
                        Divider()
                        MinutesField(label: "Descanso largo", value: $longBreak, range: 1...120)
                    }
                    .cardFieldStyle()

                    DisclosureGroup(isExpanded: $showingAdvanced) {
                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Stepper(value: repetitionsValue, in: 0...99) {
                                    HStack {
                                        Text("Repetir secuencia")
                                        Spacer()
                                        Text(repetitionsValue.wrappedValue == 0 ? "∞" : "\(repetitionsValue.wrappedValue)")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text("∞ = en bucle (baja a 0)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            CheckboxRow(label: "Auto-iniciar siguiente fase", isOn: $autoStart)
                            CheckboxRow(label: "Pausar al finalizar sesión", isOn: $pauseOnEnd)
                            HStack {
                                Text("Sonido")
                                Spacer()
                                Picker("", selection: $sound) {
                                    ForEach(soundOptions, id: \.key) { option in
                                        Text(option.label).tag(option.key)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                            }
                            CheckboxRow(label: "Vibración", isOn: $vibration)
                        }
                        .padding(.top, 10)
                    } label: {
                        Text("Opciones avanzadas").fontWeight(.medium)
                    }
                    .tint(.primary)
                    .cardFieldStyle()

                    HStack(spacing: 12) {
                        Button {
                            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                                aviso = "Escribe un nombre para tu pomodoro."
                            } else {
                                Task { await save() }
                            }
                        } label: {
                            HStack {
                                if isSaving {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(existing == nil ? "Guardar pomodoro" : "Guardar cambios").fontWeight(.semibold)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .foregroundStyle(.white)
                        .disabled(isSaving)

                        Button("Cancelar") { dismiss() }
                            .buttonStyle(.bordered)
                            .tint(.gray)
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)

                    Text("Ejemplo: \(work) min trabajo → \(shortBreak) min descanso corto → cada \(cycles) ciclos, \(longBreak) min descanso largo\(repetitionsText.trimmingCharacters(in: .whitespaces).isEmpty ? " (en bucle)" : "")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardFieldStyle()

                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { populateFromExisting() }
            .avisoGuardar($aviso)
        }
    }

    private func save() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            var body: [String: Any] = [
                "name": name,
                "work": work,
                "short_break": shortBreak,
                "long_break": longBreak,
                "cycles": cycles,
                "auto_start": autoStart ? 1 : 0,
                "pause_on_end": pauseOnEnd ? 1 : 0,
                "sound": sound,
                "vibration": vibration ? 1 : 0,
            ]
            // Vacío = en bucle: se omite "repetitions" para que el servidor
            // lo guarde como null, en vez de forzar un número de vueltas.
            if let repetitions = Int(repetitionsText.trimmingCharacters(in: .whitespaces)), repetitions > 0 {
                body["repetitions"] = repetitions
            }
            if let existing {
                let _: Pomodoro = try await session.client.request(
                    "pomodoros/\(existing.id)",
                    method: "PUT",
                    body: body
                )
            } else {
                let created: Pomodoro = try await session.client.request(
                    "pomodoros",
                    method: "POST",
                    body: body
                )
                if startAfterCreate { onStart?(created) }
            }
            onCreated()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

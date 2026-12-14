//
//  AlarmasView.swift
//  TomatitoEnfocado
//
//  Tela "Alarmas": gestión completa (listar, activar/desactivar, editar,
//  eliminar, crear).
//

import SwiftUI

struct AlarmasView: View {
    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var alarmScheduler: AlarmScheduler
    @ObservedObject private var ajustes = AjustesStore.shared

    @State private var alarmas: [Alarma] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showingCreate = false
    @State private var editingAlarma: Alarma?
    /// Borrados desde aquí: una actualización pedida antes no debe volver a mostrarlos.
    @State private var eliminados: Set<Int> = []
    /// Sube al activar o desactivar una alarma: la respuesta pedida antes ya es vieja.
    @State private var version = 0

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && alarmas.isEmpty {
                    ProgressView("Cargando...")
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Text(errorMessage).foregroundStyle(.red)
                        Button("Reintentar") { Task { await load() } }
                    }
                } else {
                    List {
                        if alarmas.isEmpty {
                            Section {
                                ContentUnavailableView(
                                    "Sin alarmas",
                                    systemImage: "alarm",
                                    description: Text("Todavía no has creado ninguna alarma.")
                                )
                            }
                            .listRowInsets(EdgeInsets())
                        } else {
                            Section {
                                ForEach(alarmas) { alarma in
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle().fill(Color.red.opacity(0.12))
                                            Image(systemName: "alarm.fill")
                                                .font(.system(size: 16))
                                                .foregroundStyle(.red)
                                        }
                                        .frame(width: 36, height: 36)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(alarma.name).font(.headline)
                                            Text(hourLabel(for: alarma))
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                            Text(alarma.repeatLabel ?? alarma.repeatMode)
                                                .font(.caption)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Spacer()
                                        Button {
                                            editingAlarma = alarma
                                        } label: {
                                            Image(systemName: "pencil.circle.fill")
                                                .font(.title2)
                                                .foregroundStyle(.blue)
                                        }
                                        .buttonStyle(.plain)
                                        Toggle("", isOn: Binding(
                                            get: { alarma.isOn },
                                            set: { _ in Task { await toggle(alarma) } }
                                        ))
                                        .labelsHidden()
                                    }
                                    .padding(.vertical, 4)
                                    .contextMenu {
                                        Button {
                                            editingAlarma = alarma
                                        } label: {
                                            Label("Editar", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) {
                                            delete(alarma)
                                        } label: {
                                            Label("Eliminar", systemImage: "trash")
                                        }
                                    }
                                    // Botones explícitos al deslizar la fila — igual
                                    // que Editar/Eliminar en Recordatorios o Mail,
                                    // para no depender de tocar la fila entera.
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            delete(alarma)
                                        } label: {
                                            Label("Eliminar", systemImage: "trash")
                                        }
                                    }
                                    .swipeActions(edge: .leading) {
                                        Button {
                                            editingAlarma = alarma
                                        } label: {
                                            Label("Editar", systemImage: "pencil")
                                        }
                                        .tint(.blue)
                                    }
                                }
                            }
                        }

                        // Botón fijo "+ Nueva alarma" — misma especificación que
                        // "+ Nuevo Pomodoro" en Mi cuenta.
                        Section {
                            Button {
                                showingCreate = true
                            } label: {
                                Label("Nueva alarma", systemImage: "plus")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .listRowInsets(EdgeInsets())
                        }
                        .listRowBackground(Color.clear)
                    }
                    .refreshable { await load() }
                }
            }
            .miniPomodoroBar()
            .navigationTitle("Alarmas")
            .sheet(isPresented: $showingCreate) {
                AlarmaFormView(existing: nil, onSaved: { Task { await load() } })
                    .environmentObject(session)
            }
            .sheet(item: $editingAlarma) { alarma in
                AlarmaFormView(existing: alarma, onSaved: { Task { await load() } })
                    .environmentObject(session)
            }
        }
        .task { await load() }
        .task { await resyncLoop() }
        .onChange(of: alarmScheduler.detenciones) { _, _ in
            version += 1
            Task { try? await pedirLista() }
        }
    }

    /// "A las 07:00 (mañana)" del servidor, con la hora en el formato elegido en Ajustes.
    private func hourLabel(for alarma: Alarma) -> String {
        let hhmm = String(alarma.time.prefix(5))
        guard let label = alarma.timeLabel else { return formatHora(hhmm) }
        return label.replacingOccurrences(of: hhmm, with: formatHora(hhmm))
    }

    private func load() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            try await pedirLista()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func pedirLista() async throws {
        let pedida = version
        let nuevas: [Alarma] = try await session.client.request("alarmas")
        guard pedida == version else { return }
        alarmas = nuevas.filter { !eliminados.contains($0.id) }
        NotificationManager.shared.syncAlarmas(alarmas)
    }

    /// Con la pestaña abierta, la lista se vuelve a pedir cada 15 s: lo que se crea,
    /// cambia o borra en la web o en el reloj aparece aquí solo. Si falla, se queda
    /// la lista que había, sin avisar.
    private func resyncLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            try? await pedirLista()
        }
    }

    private func toggle(_ alarma: Alarma) async {
        do {
            try await session.client.requestRaw("alarmas/\(alarma.id)/toggle", method: "POST")
            version += 1
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ alarma: Alarma) {
        eliminados.insert(alarma.id)
        alarmas.removeAll { $0.id == alarma.id }
        Task {
            try? await session.client.requestRaw("alarmas/\(alarma.id)", method: "DELETE")
        }
    }
}

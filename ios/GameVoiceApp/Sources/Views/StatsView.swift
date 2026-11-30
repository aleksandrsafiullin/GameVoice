import SwiftUI
import GameVoiceCore

struct StatsView: View {
    @EnvironmentObject var vm: AppViewModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                latencySection
                countersSection
                eventsSection
            }
            .navigationTitle("Статистика")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Сбросить") { vm.statsTracker.reset() }
                        .foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    // MARK: - Latency section

    private var latencySection: some View {
        Section("Задержки (мс, скользящее среднее)") {
            latencyRow(label: "Захват → OCR",
                       value: vm.statsTracker.avgCaptureToOCRMs)
            latencyRow(label: "OCR → Начало синтеза",
                       value: vm.statsTracker.avgOCRToSynthMs)
            latencyRow(label: "Синтез → Первый звук",
                       value: vm.statsTracker.avgSynthToAudioMs)
        }
    }

    private func latencyRow(label: String, value: Double?) -> some View {
        HStack {
            Text(label)
            Spacer()
            if let v = value {
                Text(String(format: "%.0f мс", v))
                    .foregroundStyle(latencyColor(v))
                    .monospacedDigit()
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func latencyColor(_ ms: Double) -> Color {
        if ms < 100 { return .green }
        if ms < 300 { return .orange }
        return .red
    }

    // MARK: - Counters section

    private var countersSection: some View {
        Section("Счётчики") {
            counterRow(label: "Произнесено", value: vm.statsTracker.spokenCount, color: .green)
            counterRow(label: "Дедуплицировано", value: vm.statsTracker.dedupedCount, color: .blue)
            counterRow(label: "Удалено (dropped)", value: vm.statsTracker.droppedCount, color: .orange)
            counterRow(label: "Ошибок", value: vm.statsTracker.errorCount, color: .red)
        }
    }

    private func counterRow(label: String, value: Int, color: Color) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("\(value)")
                .foregroundStyle(color)
                .monospacedDigit()
                .fontWeight(.semibold)
        }
    }

    // MARK: - Event log section

    private var eventsSection: some View {
        Section("Последние события (до 20)") {
            if vm.statsTracker.events.isEmpty {
                Text("Нет событий")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vm.statsTracker.events.reversed()) { event in
                    eventRow(event)
                }
            }
        }
    }

    private func eventRow(_ event: PipelineEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                eventBadge(event.kind)
                VStack(alignment: .leading, spacing: 1) {
                    if let speaker = event.speaker {
                        Text(speaker)
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }
                    Text(event.text.prefix(60))
                        .font(.caption)
                        .lineLimit(1)
                }
                Spacer()
                Text(timeString(event.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let ms = event.captureToOCRMs {
                Text(String(format: "OCR: %.0fмс", ms))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !event.detail.isEmpty {
                Text(event.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func eventBadge(_ kind: EventKind) -> some View {
        let (label, color): (String, Color) = {
            switch kind {
            case .spoken:  return ("▶", .green)
            case .deduped: return ("=", .blue)
            case .dropped: return ("✕", .orange)
            case .error:   return ("!", .red)
            case .ocrEmpty: return ("○", .secondary)
            case .ocrJitter: return ("~", .gray)
            }
        }()
        return Text(label)
            .font(.caption2.bold())
            .foregroundStyle(color)
            .frame(width: 16)
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}

#Preview {
    StatsView()
        .environmentObject(AppViewModel())
}

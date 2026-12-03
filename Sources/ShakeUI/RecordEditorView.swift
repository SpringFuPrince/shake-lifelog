import SwiftUI
import ShakeCore
import PhotosUI

enum EditorFocus: Hashable { case title, note, activity, duration }

public struct RecordEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: RecordDraft
    @State private var photo: Data?
    @State private var photoTime: MediaStore.PhotoTimestamp?
    @State private var loadingPhoto = false
    @State private var selection: PhotosPickerItem?
    @State private var weightInput: String
    @State private var durationInput: String
    let allowsPhotoSelection: Bool
    let alternatives: [Classification]
    let classificationMessage: String?
    let lastWeight: Double?
    let onSave: (RecordDraft, Data?) async throws -> Void
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var adjustsTime = false
    @FocusState private var focus: EditorFocus?

    public init(draft: RecordDraft, photo: Data? = nil, alternatives: [Classification] = [],
                classificationMessage: String? = nil,
                lastWeight: Double? = nil, allowsPhotoSelection: Bool = false,
                preservesLegacyCategory: Bool = false,
                onSave: @escaping (RecordDraft, Data?) async throws -> Void) {
        var form = draft
        if draft.category == .daily && !preservesLegacyCategory {
            form.select(.knowledge, lastWeight: lastWeight)
            form.needsCategory = draft.needsCategory
        }
        #if os(iOS)
        if !preservesLegacyCategory { Self.prefillWeight(in: &form, lastWeight: lastWeight) }
        _weightInput = State(initialValue: form.payload.weight.map { String($0) } ?? "")
        #else
        _weightInput = State(initialValue: form.payload.weightInherited == true ? "" : form.payload.weight.map { String($0) } ?? "")
        #endif
        _draft = State(initialValue: form)
        _photo = State(initialValue: photo)
        _durationInput = State(initialValue: draft.payload.durationMinutes.map { String($0) } ?? "")
        self.alternatives = alternatives
        self.classificationMessage = classificationMessage
        self.lastWeight = lastWeight
        self.allowsPhotoSelection = allowsPhotoSelection
        self.onSave = onSave
    }

    private var sheetTitle: String { draft.source == .camera ? "确认记录" : "记录卡片" }
    private var saveTitle: String { isSaving ? "保存中" : "保存" }
    private var saveDisabled: Bool { !draft.canSave || !validNumbers || isSaving || loadingPhoto }

    public var body: some View {
        #if os(macOS)
        ReliefSheet(title: sheetTitle) {
            editorContent.scrollIndicators(.never)
        } actions: {
            ActionKey(title: "取消", symbol: "xmark") { dismiss() }
                .frame(width: 90)
                .keyboardShortcut(.cancelAction)
            ActionKey(title: saveTitle, symbol: "checkmark", strong: true) { save() }
                .frame(width: 100)
                .keyboardShortcut(.defaultAction)
                .disabled(saveDisabled)
        }
        #else
        NavigationStack {
            editorContent
                .navigationTitle(sheetTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saveTitle) { save() }.disabled(saveDisabled).fontWeight(.semibold)
                    }
                }
        }
        #endif
    }

    private var editorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let photo {
                    RecordPhoto(data: photo)
                        .frame(maxWidth: .infinity, minHeight: 178, maxHeight: 178)
                        .clipped()
                        .clipShape(.rect(cornerRadius: 20))
                        .padding(4)
                        .relief(.rect(cornerRadius: 24), inset: true, depth: 5)
                }

                if draft.needsCategory, let classificationMessage {
                    Text(classificationMessage).font(.subheadline).foregroundStyle(Alloy.muted)
                }
                if draft.needsCategory, !alternatives.isEmpty {
                    Text("建议类别 " + suggestedCategories.joined(separator: "、"))
                        .font(.caption).foregroundStyle(Alloy.muted)
                }
                CategoryBank(selection: draft.needsCategory ? [] : [draft.category], purpose: .editor) { category in
                    RecordFeedback.play(.choice)
                    focus = nil
                    let changed = draft.category != category
                    draft.select(category, lastWeight: lastWeight)
                    if changed {
                        #if os(iOS)
                        Self.prefillWeight(in: &draft, lastWeight: lastWeight)
                        weightInput = draft.payload.weight.map { String($0) } ?? ""
                        #else
                        weightInput = ""
                        #endif
                        durationInput = ""
                    }
                }

                fields.modifier(ShakeCard())
                HStack(spacing: 12) {
                    Button {
                        RecordFeedback.play(.calendar)
                        focus = nil
                        adjustsTime = true
                    } label: {
                        metadata("发生时间", icon: "clock", detail: draft.capturedAt.formatted(ShakeTheme.dateTime(in: draft.timeZone)))
                    }
                    .buttonStyle(KeyPress())
                    .accessibilityIdentifier("editor.time.open")
                    if allowsPhotoSelection {
                        PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                            metadata(photo == nil ? "添加照片" : "更换照片", icon: "photo", detail: nil)
                        }
                        .buttonStyle(KeyPress())
                        .simultaneousGesture(TapGesture().onEnded { RecordFeedback.play(.photo); focus = nil })
                    }
                }
                if photo != nil && allowsPhotoSelection {
                    Button("移除照片", role: .destructive) {
                        RecordFeedback.play(.tap)
                        photo = nil; photoTime = nil; selection = nil; draft.hasPhoto = false
                    }
                    .font(.subheadline)
                }
                if let photoTime {
                    Button("使用照片拍摄时间 " + photoTime.date.formatted(ShakeTheme.dateTime(in: photoTime.timeZone))) {
                        RecordFeedback.play(.calendar)
                        draft.setEventTime(photoTime.date, timeZone: photoTime.timeZone)
                    }
                    .font(.subheadline)
                }
                if let saveError { Text(saveError).foregroundStyle(.red).font(.footnote) }
            }.padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .dismissEditingOnOutsideTap(active: focus != nil) { focus = nil }
        .background(Alloy.canvas.ignoresSafeArea())
        .sheet(isPresented: $adjustsTime) {
            OccurrenceEditor(date: draft.capturedAt, zone: draft.timeZone, close: { adjustsTime = false }) { date in
                draft.setEventTime(date)
                adjustsTime = false
            }
        }
        .task(id: selection) {
            guard let selection else { loadingPhoto = false; return }
            loadingPhoto = true
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else { throw ShakeError.missingMedia }
                try Task.checkCancellation()
                let timestamp = MediaStore.captureTime(from: data)
                photoTime = timestamp
                photo = data
                draft.hasPhoto = true
            } catch is CancellationError {
            } catch { if !Task.isCancelled { saveError = error.localizedDescription } }
            if !Task.isCancelled { loadingPhoto = false }
        }
    }

    private func metadata(_ title: String, icon: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            if let detail { Text(detail).font(.caption.monospacedDigit()).foregroundStyle(Alloy.muted) }
        }
        .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
        .padding(10)
        .relief(.rect(cornerRadius: 15), inset: true, depth: 3)
        .contentShape(Rectangle())
    }

    private var suggestedCategories: [String] {
        let proposed = Set(alternatives.map { $0.category == .daily ? ShakeCore.Category.knowledge : $0.category })
        return ShakeCore.Category.allCases.filter { proposed.contains($0) }.map(\.title)
    }

    @ViewBuilder private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch draft.category {
            case .food:
                Text("餐次").font(.subheadline.weight(.semibold))
                choices(Meal.allCases) { meal in
                    ChoiceKey(title: meal.title, selected: draft.payload.meal == meal) {
                        RecordFeedback.play(.choice)
                        draft.setMeal(meal)
                    }
                }
                Text("食用比例").font(.subheadline.weight(.semibold))
                let existing = [draft.payload.eatenPercent].compactMap { $0 }.filter { $0 > 0 }
                choices(Array(Set([25, 50, 75, 100] + existing)).sorted()) { percent in
                    ChoiceKey(title: "\(percent)%", selected: draft.payload.eatenPercent == percent) {
                        RecordFeedback.play(.choice)
                        draft.setEatenPercent(draft.payload.eatenPercent == percent ? nil : percent)
                    }
                }
                if let percent = draft.payload.eatenPercent, draft.payload.eatenPercentConfirmed != true {
                    Button("确认历史食用比例 \(percent)%") { draft.setEatenPercent(percent) }
                }
                textField("备注（选填）", keyPath: \.note, key: .note)
            case .weight:
                WeightRuler(weight: $weightInput)
                    .onChange(of: weightInput) { _, value in
                        guard draft.category == .weight else { return }
                        draft.payload.weight = Double(value.replacingOccurrences(of: ",", with: "."))
                        draft.payload.weightInherited = false
                    }
                #if os(macOS)
                if let lastWeight {
                    Button("沿用上次 " + lastWeight.formatted() + " kg") {
                        RecordFeedback.play(.choice)
                        weightInput = String(lastWeight)
                        draft.payload.weight = lastWeight
                        draft.payload.weightInherited = false
                    }
                }
                #endif
                textField("备注（选填）", keyPath: \.note, key: .note)
            case .mood:
                choices(Mood.allCases) { mood in
                    ChoiceKey(title: mood.title, selected: draft.payload.mood == mood) {
                        RecordFeedback.play(.choice)
                        draft.setMood(draft.payload.mood == mood ? nil : mood)
                    }
                }
                if let mood = draft.payload.mood, draft.payload.moodConfirmed != true {
                    Button("确认历史心情「\(mood.title)」") { draft.setMood(mood) }
                }
                textField("想说点什么？（选填）", keyPath: \.note, key: .note)
            case .knowledge:
                textField("标题（选填）", keyPath: \.title, key: .title)
                textField("内容 / 摘录", keyPath: \.content, key: .note, multiline: true)
            case .sport:
                textField("运动类型", keyPath: \.activity, key: .activity)
                DurationControl(duration: $durationInput, focus: $focus)
                    .onChange(of: durationInput) { _, value in draft.payload.durationMinutes = Int(value) }
                textField("备注（选填）", keyPath: \.note, key: .note)
            case .daily:
                textField("备注", keyPath: \.note, key: .note, multiline: true)
            }
        }
        .padding(15)
    }

    private func choices<T: Hashable, Content: View>(_ values: [T],
                                                     @ViewBuilder label: @escaping (T) -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 8)], spacing: 8) {
            ForEach(values, id: \.self, content: label)
        }
    }

    private func textField(_ title: String, keyPath: WritableKeyPath<RecordPayload, String?>,
                           key: EditorFocus, multiline: Bool = false) -> some View {
        TextField(title, text: Binding(
            get: { draft.payload[keyPath: keyPath] ?? "" },
            set: { draft.payload[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        ), axis: multiline ? .vertical : .horizontal)
        .lineLimit(multiline ? 3...9 : 1...1)
        .textFieldStyle(.plain)
        .focused($focus, equals: key)
        .padding(11)
        .relief(.rect(cornerRadius: 12), inset: true, depth: 2.6)
    }

    #if os(iOS)
    private static func prefillWeight(in draft: inout RecordDraft, lastWeight: Double?) {
        guard draft.category == .weight,
              draft.payload.weight == nil || draft.payload.weightInherited == true,
              let weight = lastWeight, weight.isFinite, weight > 0 else { return }
        draft.payload.weight = weight
        draft.payload.weightInherited = false
    }
    #endif

    private var validNumbers: Bool {
        (weightInput.isEmpty || draft.payload.weight != nil) &&
        (durationInput.isEmpty || draft.payload.durationMinutes != nil)
    }

    private func save() {
        focus = nil
        isSaving = true
        Task {
            do { try await onSave(draft, photo); RecordFeedback.play(.save); dismiss() }
            catch { RecordFeedback.play(.warning); saveError = error.localizedDescription }
            isSaving = false
        }
    }
}

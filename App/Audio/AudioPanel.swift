import OpenInkCore
import SwiftUI

/// Record button for the editor's navigation bar: while recording it shows
/// the elapsed time with pause and stop (decision 0031).
struct RecordControls: View {
    @Bindable var audio: NoteAudio

    var body: some View {
        switch audio.recorder.state {
        case .idle:
            Button {
                audio.pause()
                Task { await audio.recorder.start() }
            } label: {
                Label("녹음", systemImage: "mic")
            }
            .accessibilityHint("필기와 함께 소리를 녹음합니다")
        case .recording, .paused:
            HStack(spacing: 10) {
                Image(systemName: "circle.fill")
                    .foregroundStyle(audio.recorder.state == .recording ? .red : .secondary)
                    .font(.caption2)
                    .symbolEffect(.pulse, isActive: audio.recorder.state == .recording)
                Text(formatDuration(audio.recorder.elapsed))
                    .font(.body.monospacedDigit())
                    .accessibilityLabel("녹음 시간 \(formatDuration(audio.recorder.elapsed))")
                if audio.recorder.wasInterrupted {
                    Text("중단됨")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                if audio.recorder.state == .recording {
                    Button { audio.recorder.pause() } label: { Label("일시 정지", systemImage: "pause.fill") }
                } else {
                    Button { audio.recorder.resume() } label: { Label("녹음 계속", systemImage: "record.circle") }
                }
                Button { audio.recorder.stop() } label: { Label("녹음 중지", systemImage: "stop.fill") }
            }
            .labelStyle(.iconOnly)
        }
    }
}

/// The note's recordings: play, scrub, speed, jump from ink, share, delete
/// and the transcript. Floats over the bottom of the canvas so the ink stays
/// visible.
struct AudioPanel: View {
    @Bindable var audio: NoteAudio
    @Bindable var document: NoteDocument
    @State private var confirmsDelete = false
    @State private var showsTranscript = true
    @State private var search = ""
    /// Scrubber position while dragging.
    @State private var scrubbing: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let recording = audio.current {
                if audio.fileIsMissing {
                    Label("오디오 파일을 찾을 수 없습니다", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    controls
                }
                if showsTranscript { transcript(of: recording) }
            } else if audio.recordings.isEmpty {
                Text("녹음이 없습니다. 위의 마이크 버튼으로 녹음하세요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: 560)
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
        .confirmationDialog("이 녹음을 삭제할까요?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("녹음 삭제", role: .destructive) {
                if let id = audio.selected {
                    audio.close()
                    audio.showsPanel = true
                    document.deleteRecording(id)
                }
            }
        } message: {
            Text("오디오와 받아쓰기가 함께 삭제되며 되돌릴 수 없습니다.")
        }
        .onAppear {
            if audio.selected == nil, let last = audio.recordings.last { audio.select(last.id) }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(audio.recordings) { recording in
                    Button {
                        audio.select(recording.id)
                    } label: {
                        Text(verbatim: "\(title(of: recording)) · \(formatDuration(recording.duration))")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform")
                    Text(audio.current.map(title(of:)) ?? String(localized: "녹음"))
                        .lineLimit(1)
                    if audio.recordings.count > 1 { Image(systemName: "chevron.down").font(.caption) }
                }
                .font(.subheadline.weight(.semibold))
            }
            .disabled(audio.recordings.isEmpty)
            Spacer()
            if let recording = audio.current, !audio.fileIsMissing {
                Toggle(isOn: $audio.jumpsFromInk) {
                    Label("필기로 이동", systemImage: "hand.point.up.left")
                }
                .toggleStyle(.button)
                .accessibilityHint("필기를 누르면 그때 녹음된 곳부터 재생합니다")
                Toggle(isOn: $showsTranscript) {
                    Label("받아쓰기", systemImage: "text.quote")
                }
                .toggleStyle(.button)
                ShareLink(item: document.recordingURL(recording)) {
                    Label("오디오 공유", systemImage: "square.and.arrow.up")
                }
            }
            if audio.current != nil {
                Button(role: .destructive) { confirmsDelete = true } label: {
                    Label("녹음 삭제", systemImage: "trash")
                }
            }
            Button { audio.close() } label: {
                Label("닫기", systemImage: "xmark")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { audio.togglePlay() } label: {
                Label(audio.isPlaying ? "일시 정지" : "재생", systemImage: audio.isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.borderless)
            .disabled(audio.recorder.state != .idle)
            Text(formatDuration(scrubbing ?? audio.time))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Slider(value: Binding(get: { scrubbing ?? audio.time }, set: { scrubbing = $0 }),
                   in: 0...max(audio.duration, 0.1)) { editing in
                if !editing, let scrubbing {
                    audio.seek(to: scrubbing)
                    self.scrubbing = nil
                }
            }
            .accessibilityLabel("재생 위치")
            Text(formatDuration(audio.duration))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Menu {
                Picker("재생 속도", selection: $audio.rate) {
                    ForEach(NoteAudio.rates, id: \.self) { rate in
                        Text(rateLabel(rate)).tag(rate)
                    }
                }
            } label: {
                Text(rateLabel(audio.rate))
                    .font(.footnote.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
            }
            .accessibilityLabel("재생 속도")
        }
    }

    @ViewBuilder
    private func transcript(of recording: Recording) -> some View {
        if audio.transcribing.contains(recording.id) {
            HStack(spacing: 8) {
                ProgressView()
                Text("받아쓰는 중…").font(.footnote).foregroundStyle(.secondary)
            }
        } else if let transcript = document.transcript(of: recording) {
            if transcript.segments.isEmpty {
                Text("받아쓴 말이 없습니다.").font(.footnote).foregroundStyle(.secondary)
            } else {
                transcriptList(transcript)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let note = audio.dictationNote {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    Task { await audio.transcribe(recording) }
                } label: {
                    Label("받아쓰기", systemImage: "text.quote")
                }
                .font(.footnote)
                .disabled(audio.fileIsMissing)
            }
        }
    }

    private func transcriptList(_ transcript: Transcript) -> some View {
        let matches = Set(transcript.segments(matching: search))
        let playing = transcript.segment(at: audio.time)
        return VStack(alignment: .leading, spacing: 6) {
            TextField("받아쓰기에서 찾기", text: $search)
                .textFieldStyle(.roundedBorder)
                .font(.footnote)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(transcript.segments.indices, id: \.self) { index in
                            let segment = transcript.segments[index]
                            if search.isEmpty || matches.contains(index) {
                                Button {
                                    audio.seek(to: segment.start)
                                    if !audio.isPlaying { audio.play() }
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(formatDuration(segment.start))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Text(segment.text)
                                            .font(.callout)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(index == playing ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                    }
                }
                .frame(maxHeight: 180)
                .onChange(of: playing) { _, index in
                    guard let index, audio.isPlaying, search.isEmpty else { return }
                    withAnimation { proxy.scrollTo(index, anchor: .center) }
                }
            }
        }
    }

    private func title(of recording: Recording) -> String {
        recording.start.formatted(date: .abbreviated, time: .shortened)
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "1×" : rate == 1.5 ? "1.5×" : "2×"
    }
}

/// While "jump from ink" is on: a tap on the canvas plays from when the ink
/// under it was written. Takes the touches so nothing is drawn meanwhile.
struct InkJumpOverlay: View {
    let audio: NoteAudio
    @State private var missed = false

    var body: some View {
        Color.black.opacity(0.001)
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .local) { location in
                guard let canvas = audio.canvas else { return }
                let point = CGPoint(x: (location.x + canvas.contentOffset.x) / canvas.zoomScale,
                                    y: (location.y + canvas.contentOffset.y) / canvas.zoomScale)
                missed = !audio.jump(at: point)
            }
            .overlay(alignment: .top) {
                Label(missed ? "이 필기는 녹음 중에 쓰지 않았습니다" : "필기를 누르면 그때부터 재생합니다",
                      systemImage: "hand.point.up.left")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
            }
    }
}

import OpenInkCore
import SwiftUI

/// App settings: writing behavior, new-note defaults, and about.
struct SettingsView: View {
    @Bindable var library: Library
    @Bindable private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var backup: LibraryBackup?
    @State private var exportsBackup = false
    @State private var importsBackup = false
    @State private var backupMessage: String?

    private let repository = URL(string: "https://github.com/Jangmyun/openink")!

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        Toggle(isOn: $settings.fingerDrawing) {
                            Label("손가락으로 그리기", systemImage: "hand.point.up.left")
                        }
                        Toggle(isOn: $settings.shapeSnapping) {
                            Label("그리고 멈추면 도형으로 보정", systemImage: "triangle")
                        }
                        Toggle(isOn: $settings.fingerTapUndo) {
                            Label("두 손가락 탭 실행 취소 · 세 손가락 탭 다시 실행", systemImage: "hand.tap")
                        }
                    } header: {
                        Text("필기")
                    } footer: {
                        Text("손가락으로 그리기를 끄면 Apple Pencil로만 쓰고 손가락으로는 화면을 움직입니다.")
                    }

                    Section {
                        RecognitionLanguagePicker(choice: $settings.textRecognitionLanguage)
                            // Search reads handwriting in the same languages: re-index gradually.
                            .onChange(of: settings.textRecognitionLanguage) { library.indexHandwriting() }
                    } header: {
                        Text("손글씨 인식")
                    } footer: {
                        Text(recognitionFooter)
                    }

                    Section {
                        Toggle(isOn: $settings.keepRecordingWhenLocked) {
                            Label("화면이 잠겨도 녹음 계속", systemImage: "lock")
                        }
                    } header: {
                        Text("오디오 녹음")
                    } footer: {
                        Text("끄면 화면이 잠기거나 다른 앱으로 넘어갈 때 녹음이 일시 정지되고, 그때까지 녹음된 부분은 노트에 저장됩니다.")
                    }

                    Section {
                        Label {
                            Text(library.isCloud ? String(localized: "iCloud Drive에 저장하고 다른 기기와 동기화합니다") : String(localized: "이 기기에만 저장합니다"))
                        } icon: {
                            Image(systemName: library.isCloud ? "icloud" : "ipad")
                        }
                    } header: {
                        Text("저장 위치")
                    } footer: {
                        if !library.isCloud {
                            Text("iCloud에 로그인하고 iCloud Drive를 켜면 다음 실행부터 노트가 iCloud로 옮겨집니다.")
                        } else {
                            Text("두 기기에서 같은 노트를 고치면 블록 단위로 합쳐집니다. 양쪽에서 같은 텍스트 상자를 고친 경우 둘 다 남습니다.")
                        }
                    }

                    Section("새 노트") {
                        NavigationLink {
                            PaperSettingsView(paper: $library.defaultPaper, isDefault: true, makeDefault: {}, showsDefaultButton: false)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .padding(.top, 12)
                                .navigationTitle("기본 종이")
                        } label: {
                            HStack {
                                Label("기본 종이", systemImage: "doc.plaintext")
                                Spacer()
                                Image(uiImage: PaperRenderer.swatch(library.defaultPaper, size: CGSize(width: 44, height: 32), scale: 0.6))
                                    .clipShape(.rect(cornerRadius: 4))
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator, lineWidth: 0.5))
                            }
                        }
                    }

                    Section {
                        Button {
                            do {
                                backup = try LibraryBackup(directory: library.store.directory)
                                exportsBackup = true
                            } catch {
                                backupMessage = String(localized: "백업을 만들 수 없습니다: \(error.localizedDescription)")
                            }
                        } label: {
                            Label("백업 내보내기", systemImage: "externaldrive.badge.icloud")
                        }
                        Button { importsBackup = true } label: {
                            Label("백업에서 복원", systemImage: "arrow.counterclockwise.icloud")
                        }
                    } header: {
                        Text("백업")
                    } footer: {
                        Text("모든 노트를 폴더 하나로 파일 앱(iCloud Drive 등)에 저장합니다. 복원하면 백업에 있고 지금 없는 노트만 추가되며, 기존 노트는 바뀌지 않습니다.")
                    }

                    TipJarSection()

                    Section("정보") {
                        LabeledContent("버전", value: version)
                        LabeledContent("라이선스", value: "AGPL-3.0")
                        NavigationLink("오픈소스 라이선스") { AcknowledgementsView() }
                        Link(destination: repository) {
                            Label("GitHub에서 소스 보기", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                }
                #if DEBUG
                .task {
                    guard DebugLaunch.ui == "tips" else { return }
                    try? await Task.sleep(for: .milliseconds(500))
                    withAnimation { proxy.scrollTo(TipJarSection.scrollID, anchor: .center) }
                }
                #endif
            }
            .fileExporter(isPresented: $exportsBackup, document: backup, contentType: .folder,
                          defaultFilename: LibraryBackup.defaultName) { result in
                if case .success = result { backupMessage = String(localized: "백업을 저장했습니다.") }
                backup = nil
            }
            .fileImporter(isPresented: $importsBackup, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result else { return }
                if let added = library.restore(from: url) {
                    backupMessage = added == 0 ? String(localized: "새로 추가할 노트가 없습니다.") : String(localized: "노트 \(added)개를 복원했습니다.")
                }
            }
            .alert(backupMessage ?? "", isPresented: isPresent($backupMessage)) {
                Button("확인", role: .cancel) {}
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }

    /// What "Convert to Text" reads in with the current choice, and what it can't read.
    private var recognitionFooter: String {
        let resolution = InkTextRecognizer.resolution(choice: settings.textRecognitionLanguage)
        let names = resolution.languages.map(InkTextRecognizer.name(of:)).formatted(.list(type: .and))
        var footer = String(localized: "텍스트로 변환과 손글씨 검색에서 읽는 언어: \(names). 인식은 기기 안에서만 하며, 언어를 바꾸면 노트를 천천히 다시 읽습니다.")
        if !resolution.unsupported.isEmpty {
            let missing = resolution.unsupported.map(InkTextRecognizer.name(of:)).formatted(.list(type: .and))
            footer += " " + String(localized: "\(missing) 글씨는 인식할 수 없습니다.")
        }
        return footer
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

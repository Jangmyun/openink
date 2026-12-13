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

    #if targetEnvironment(macCatalyst)
    private static let deviceSymbol = "laptopcomputer"
    #else
    private static let deviceSymbol = "ipad"
    #endif

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // On the Mac the mouse or trackpad always draws and there are no finger taps.
                    #if !targetEnvironment(macCatalyst)
                    Toggle(isOn: $settings.fingerDrawing) {
                        Label("손가락으로 그리기", systemImage: "hand.point.up.left")
                    }
                    #endif
                    Toggle(isOn: $settings.shapeSnapping) {
                        Label("그리고 멈추면 도형으로 보정", systemImage: "triangle")
                    }
                    #if !targetEnvironment(macCatalyst)
                    Toggle(isOn: $settings.fingerTapUndo) {
                        Label("두 손가락 탭 실행 취소 · 세 손가락 탭 다시 실행", systemImage: "hand.tap")
                    }
                    #endif
                } header: {
                    Text("필기")
                } footer: {
                    #if targetEnvironment(macCatalyst)
                    Text("마우스나 트랙패드로 끌어서 쓰고, 스크롤해서 화면을 움직입니다.")
                    #else
                    Text("손가락으로 그리기를 끄면 Apple Pencil로만 쓰고 손가락으로는 화면을 움직입니다.")
                    #endif
                }

                Section {
                    Label {
                        Text(library.isCloud ? String(localized: "iCloud Drive에 저장하고 다른 기기와 동기화합니다") : String(localized: "이 기기에만 저장합니다"))
                    } icon: {
                        Image(systemName: library.isCloud ? "icloud" : Self.deviceSymbol)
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
                    #if targetEnvironment(macCatalyst)
                    Text("모든 노트를 폴더 하나로 원하는 위치(iCloud Drive 등)에 저장합니다. 복원하면 백업에 있고 지금 없는 노트만 추가되며, 기존 노트는 바뀌지 않습니다.")
                    #else
                    Text("모든 노트를 폴더 하나로 파일 앱(iCloud Drive 등)에 저장합니다. 복원하면 백업에 있고 지금 없는 노트만 추가되며, 기존 노트는 바뀌지 않습니다.")
                    #endif
                }

                Section("정보") {
                    LabeledContent("버전", value: version)
                    LabeledContent("라이선스", value: "AGPL-3.0")
                    NavigationLink("오픈소스 라이선스") { AcknowledgementsView() }
                    Link(destination: repository) {
                        Label("GitHub에서 소스 보기", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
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

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

import SwiftUI
import TackCore

struct MainView: View {
    @Bindable var store: TackStore
    var updater: AppUpdater

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 195, ideal: 215, max: 260)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .inspector(isPresented: $store.showInspector) {
                    InspectorView(store: store)
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
                }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.openQuickCheckIn()
                } label: {
                    Label("快速打卡", systemImage: "checkmark.circle")
                }
                .help("快速打卡 (⌘U)")

                Button {
                    store.showNewObjective = true
                } label: {
                    Label("新建目标", systemImage: "plus")
                }
                .help("新建目标 (⌘N)")

                Button {
                    store.showCommandPalette = true
                } label: {
                    Label("命令面板", systemImage: "magnifyingglass")
                }
                .help("命令面板 (⌘K)")

                Button {
                    store.showInspector.toggle()
                } label: {
                    Label("检查器", systemImage: "sidebar.right")
                }
                .help("显示/隐藏检查器 (⌥⌘I)")
            }
        }
        .overlay(alignment: .bottom) {
            if let message = store.statusMessage {
                Text(message)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: store.statusMessage)
        .sheet(isPresented: $store.showQuickCheckIn) {
            QuickCheckInSheet(store: store, initialKRId: store.quickCheckInKRId)
        }
        .sheet(isPresented: $store.showCommandPalette) {
            CommandPaletteSheet(store: store)
        }
        .sheet(isPresented: $store.showNewCycle) {
            NewCycleSheet(store: store)
        }
        .sheet(isPresented: $store.showNewObjective) {
            if let cycle = store.activeCycle {
                NewObjectiveSheet(store: store, cycleId: cycle.id)
            }
        }
        .sheet(isPresented: $store.showNewKR) {
            if let objId = store.newKRObjectiveId {
                NewKRSheet(store: store, objectiveId: objId)
            }
        }
        .alert("操作失败", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var sidebarContent: some View {
        List(selection: $store.selection) {
            Section("视图") {
                Label("本周聚焦", systemImage: "scope")
                    .tag(SidebarSelection.focus)

                HStack {
                    Label("变更台账", systemImage: "clock.arrow.circlepath")
                    Spacer()
                    if store.totalRevisionCount > 0 {
                        Text("\(store.totalRevisionCount)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(SidebarSelection.revisions)

                Label("总结归档", systemImage: "doc.text")
                    .tag(SidebarSelection.summaries)
            }

            Section {
                ForEach(store.workspace.cycles) { cycle in
                    let stats = store.stats(for: cycle.id)
                    HStack {
                        Label {
                            Text(cycle.title)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: cycle.status == .active ? "calendar.circle.fill" : "calendar")
                                .foregroundStyle(cycle.status == .active ? Color.accentColor : Color.secondary)
                        }
                        Spacer()
                        Text(ProgressCalculator.formattedScore(stats.progress, mode: cycle.scoringMode))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .tag(SidebarSelection.cycle(cycle.id))
                }
            } header: {
                HStack {
                    Text("周期")
                    Spacer()
                    Button {
                        store.showNewCycle = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                    .help("新建周期")
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("塔克目标")
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.selection {
        case .focus:
            FocusView(store: store)
        case .cycle(let cycleId):
            if let cycle = store.cycle(id: cycleId) {
                CycleDetailView(store: store, cycle: cycle)
            } else {
                emptyCycleState
            }
        case .revisions:
            RevisionsView(store: store)
        case .summaries:
            SummaryStudioView(store: store)
        case nil:
            emptyCycleState
        }
    }

    private var emptyCycleState: some View {
        ContentUnavailableView {
            Label("还没有 OKR 周期", systemImage: "calendar.badge.plus")
        } description: {
            Text("创建一个周期（如季度、双月或月度）开始追踪目标与变更。")
        } actions: {
            Button("新建周期") {
                store.showNewCycle = true
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

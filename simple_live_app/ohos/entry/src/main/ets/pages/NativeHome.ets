import OhosNativeHomePlugin from '../plugins/OhosNativeHomePlugin'
import window from '@ohos.window'
import { uiMaterial } from '@kit.ArkUI'

interface NativeHomeRoom {
  siteId: string
  roomId: string
  siteName: string
  title: string
  anchorName: string
  coverUrl: string
  viewerCount: number
  isLive: boolean
}

interface NativeHomeSite {
  id: string
  name: string
}

interface NativeHomeSnapshot {
  version: number
  sites: NativeHomeSite[]
  recommend: NativeHomeRoom[]
  follow: NativeHomeRoom[]
  history: NativeHomeRoom[]
  errors?: string[]
}

interface NativeHomeSnapshotArgs {
  version: number
  siteId?: string
}

interface NativeHomeNavigateArgs {
  destination: string
  siteId?: string
}

interface NativeHomeRoomArgs {
  siteId: string
  roomId: string
}

@Component
export struct NativeHome {
  @StorageLink('nativeHomeReady') @Watch('onBridgeReady') private bridgeReady: boolean = false
  @StorageLink('nativeHomeGlassMode') private glassMode: string = 'auto'
  @State private selectedTab: number = 0
  @State private availableWidth: number = 360
  @State private selectedSite: string = ''
  @State private loading: boolean = true
  @State private refreshing: boolean = false
  @State private errorMessage: string = ''
  @State private sites: NativeHomeSite[] = []
  @State private recommendations: NativeHomeRoom[] = []
  @State private follows: NativeHomeRoom[] = []
  @State private histories: NativeHomeRoom[] = []
  @State private topInset: number = 24
  @State private bottomInset: number = 16
  @State private leftInset: number = 0
  @State private rightInset: number = 0
  @State private followMode: number = 1
  private readonly tabs: string[] = ['首页', '关注', '分区', '我的']
  private readonly ultraThinMaterial: uiMaterial.Material =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THIN })
  private readonly thinMaterial: uiMaterial.Material =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THIN })
  private readonly regularMaterial: uiMaterial.Material =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.REGULAR })
  private readonly ultraThickMaterial: uiMaterial.Material =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THICK })
  private readonly gameCategories: string[] = ['全部网游', '英雄联盟', '无畏契约', '三角洲行动', 'CS2', '吃鸡行动', '仙境传说3', 'APEX英雄', '暗区突围：无限', '守望先锋', 'lol云顶之弈', 'DOTA2', '永劫无间', '漫威争锋', '命运方舟', '显示全部']
  private readonly mobileCategories: string[] = ['全部手游', '王者荣耀', '王者万象棋', '火影忍者手游', '和平精英', '崩坏：星穹铁道', '原神', '蛋仔派对']
  private disposed: boolean = false
  private retryTimer: number = -1
  private requestId: number = 0
  private hostWindow?: window.Window
  private readonly avoidAreaListener: (event: window.AvoidAreaOptions) => void =
    (_event: window.AvoidAreaOptions): void => this.updateSafeInsets()

  aboutToAppear(): void {
    this.disposed = false
    this.observeSafeInsets()
    if (this.bridgeReady) this.loadSnapshot(false, 0)
  }

  private onBridgeReady(): void {
    if (this.bridgeReady && !this.disposed) this.loadSnapshot(false, 0)
  }

  aboutToDisappear(): void {
    this.disposed = true
    this.requestId++
    this.hostWindow?.off('avoidAreaChange', this.avoidAreaListener)
    this.hostWindow = undefined
    if (this.retryTimer >= 0) {
      clearTimeout(this.retryTimer)
      this.retryTimer = -1
    }
  }

  private async observeSafeInsets(): Promise<void> {
    try {
      const hostWindow = await window.getLastWindow(getContext(this))
      if (this.disposed) return
      this.hostWindow = hostWindow
      this.updateSafeInsets()
      hostWindow.on('avoidAreaChange', this.avoidAreaListener)
    } catch (error) {
      // Keep conservative insets until the host window becomes available.
    }
  }

  private updateSafeInsets(): void {
    if (!this.hostWindow || this.disposed) return
    const system = this.hostWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
    const cutout = this.hostWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT)
    const navigation = this.hostWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
    this.topInset = px2vp(Math.max(system.topRect.height, cutout.topRect.height))
    this.bottomInset = px2vp(Math.max(system.bottomRect.height, navigation.bottomRect.height))
    this.leftInset = px2vp(Math.max(system.leftRect.width, cutout.leftRect.width, navigation.leftRect.width))
    this.rightInset = px2vp(Math.max(system.rightRect.width, cutout.rightRect.width, navigation.rightRect.width))
  }

  private async loadSnapshot(refresh: boolean, attempt: number): Promise<void> {
    const request = ++this.requestId
    this.errorMessage = ''
    if (refresh) {
      this.refreshing = true
    } else {
      this.loading = true
    }
    try {
      const args: NativeHomeSnapshotArgs = { version: 1, siteId: this.selectedSite }
      const raw = await OhosNativeHomePlugin.invoke(refresh ? 'refresh' : 'getSnapshot', args)
      if (this.disposed || request !== this.requestId) return
      const snapshot = JSON.parse(raw as string) as NativeHomeSnapshot
      if (snapshot.version !== 1) {
        throw new Error('unsupported native home version')
      }
      this.sites = snapshot.sites ?? []
      this.recommendations = snapshot.recommend ?? []
      this.follows = snapshot.follow ?? []
      this.histories = snapshot.history ?? []
      this.errorMessage = snapshot.errors?.join('；') ?? ''
      this.loading = false
      this.refreshing = false
    } catch (error) {
      if (this.disposed || request !== this.requestId) return
      // The ArkUI page can appear before Dart has finished initializing its services.
      if (!refresh && attempt < 4) {
        this.retryTimer = setTimeout(() => {
          this.retryTimer = -1
          this.loadSnapshot(false, attempt + 1)
        }, 400 * (attempt + 1))
        return
      }
      this.loading = false
      this.refreshing = false
      this.errorMessage = '暂时无法加载，请稍后重试'
    }
  }

  private rooms(): NativeHomeRoom[] {
    const source = this.selectedTab === 1 ? this.follows :
      this.selectedTab === 3 ? this.histories : this.recommendations
    if (this.selectedSite === 'live') return source.filter((room: NativeHomeRoom) => room.isLive)
    if (this.selectedSite === 'offline') return source.filter((room: NativeHomeRoom) => !room.isLive)
    if (this.selectedSite.length === 0) return source
    return source.filter((room: NativeHomeRoom) => room.siteId === this.selectedSite)
  }

  private changeTab(index: number): void {
    this.selectedTab = index
    if (index === 3) this.selectedSite = ''
  }

  private async navigate(destination: string, siteId: string = ''): Promise<void> {
    try {
      const args: NativeHomeNavigateArgs = { destination: destination, siteId: siteId }
      await OhosNativeHomePlugin.invoke('navigate', args)
      if (!this.disposed) this.loadSnapshot(false, 0)
    } catch (error) {
      this.errorMessage = '页面打开失败，请重试'
    }
  }

  private async openRoom(room: NativeHomeRoom): Promise<void> {
    try {
      const args: NativeHomeRoomArgs = { siteId: room.siteId, roomId: room.roomId }
      await OhosNativeHomePlugin.invoke('openRoom', args)
      if (!this.disposed) this.loadSnapshot(false, 0)
    } catch (error) {
      this.errorMessage = '直播间打开失败，请重试'
    }
  }

  private columns(): string {
    const contentWidth = this.availableWidth >= 720 ? this.availableWidth - 184 : this.availableWidth
    if (contentWidth >= 1080) return '1fr 1fr 1fr 1fr'
    if (contentWidth >= 760) return '1fr 1fr 1fr'
    return contentWidth >= 340 ? '1fr 1fr' : '1fr'
  }

  private siteName(room: NativeHomeRoom): string {
    if (room.siteName) return room.siteName
    const site = this.sites.find((entry: NativeHomeSite) => entry.id === room.siteId)
    return site?.name ?? room.siteId
  }

  private viewerLabel(count: number): string {
    if (!count || count <= 0) return ''
    if (count >= 100000000) return (count / 100000000).toFixed(1) + '亿'
    if (count >= 10000) return (count / 10000).toFixed(1) + '万'
    return count.toString()
  }

  private emptyTitle(): string {
    if (this.selectedTab === 1) return '还没有关注的主播'
    if (this.selectedTab === 3) return '还没有观看记录'
    return '暂无直播内容'
  }

  private glassEnabled(): boolean {
    // HarmonyOS liquid glass is temporarily disabled for every selectable tier.
    return false
  }

  private glassMaterial(): uiMaterial.Material {
    return this.regularMaterial
  }

  build() {
    Column() {
      Row() {
        if (this.availableWidth >= 720) {
          this.buildSidebar()
        }
        this.buildContent()
      }
      .width('100%')
      .layoutWeight(1)
      if (this.availableWidth < 720) {
        this.buildBottomBar()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
    .padding({ top: this.topInset, bottom: this.bottomInset, left: this.leftInset, right: this.rightInset })
    .onAreaChange((_old: Area, area: Area) => {
      this.availableWidth = Number(area.width)
    })
  }

  @Builder
  private tabSymbol(index: number, size: number) {
    if (index === 0) {
      SymbolGlyph($r('sys.symbol.house'))
        .fontSize(size)
        .fontColor([this.selectedTab === index ? '#1769E0' : '#717680'])
    } else if (index === 1) {
      SymbolGlyph($r('sys.symbol.heart'))
        .fontSize(size)
        .fontColor([this.selectedTab === index ? '#1769E0' : '#717680'])
    } else if (index === 2) {
      SymbolGlyph($r('sys.symbol.square_grid_2x2'))
        .fontSize(size)
        .fontColor([this.selectedTab === index ? '#1769E0' : '#717680'])
    } else {
      SymbolGlyph($r('sys.symbol.person'))
        .fontSize(size)
        .fontColor([this.selectedTab === index ? '#1769E0' : '#717680'])
    }
  }

  @Builder
  private buildSidebar() {
    Column({ space: 6 }) {
      Text('Simple Live')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor('#191B20')
        .width('100%')
        .margin({ bottom: 26 })
      ForEach(this.tabs, (tab: string, index: number) => {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 12 }) {
            this.tabSymbol(index, 21)
            Text(tab)
              .fontSize(16)
              .fontWeight(this.selectedTab === index ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedTab === index ? '#1769E0' : '#616671')
          }
          .width('100%')
          .padding({ left: 18, right: 18 })
        }
        .width('100%')
        .height(48)
        .borderRadius(8)
        .backgroundColor(this.selectedTab === index ? '#E8F0FF' : Color.Transparent)
        .onClick(() => this.changeTab(index))
      })
      Blank()
    }
    .width(184)
    .height('100%')
    .padding({ top: 24, left: 16, right: 16, bottom: 20 })
    .backgroundColor('#F5F7FA')
  }

  @Builder
  private buildHeader() {
    Row({ space: 12 }) {
      if ((this.selectedTab === 0 || this.selectedTab === 2) && this.sites.length > 0) {
        Scroll() {
          Row({ space: 18 }) {
            ForEach(this.sites, (site: NativeHomeSite) => {
              Button({ type: ButtonType.Circle }) {
                Text(site.name.substring(0, 1))
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.selectedSite === site.id ? '#1769E0' : '#4B515B')
              }
              .width(44)
              .height(44)
              .backgroundColor(this.selectedSite === site.id ? '#DCEBFF' : Color.Transparent)
              .onClick(() => this.selectedSite = this.selectedSite === site.id ? '' : site.id)
              .accessibilityText(site.name)
            }, (site: NativeHomeSite) => site.id)
          }
          .padding({ left: 14, right: 14 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('78%')
        .margin({ left: 8 })
        .height(58)
        .borderRadius(29)
        .backgroundColor('#EAF0F4')
        .systemMaterial(this.glassMaterial())
      } else {
        Text(this.tabs[this.selectedTab])
          .fontSize(32)
          .fontWeight(FontWeight.Bold)
          .fontColor('#191B20')
          .maxLines(1)
          .layoutWeight(1)
      }
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(23).fontColor(['#20242B'])
      }
      .width(50)
      .height(50)
      .backgroundColor('#EEF0F2')
      .zIndex(10)
      .onClick(() => this.navigate('search'))
      .accessibilityText('搜索直播')
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.gearshape')).fontSize(20).fontColor(['#59616D'])
      }
      .width(42)
      .height(42)
      .backgroundColor('#EEF0F2')
      .zIndex(10)
      .onClick(() => this.navigate('settings'))
      .accessibilityText('设置')
    }
    .width('100%')
    .height(this.selectedTab === 0 ? 64 : 64)
    .margin({ bottom: 12 })
  }

  @Builder
  private siteFilter(id: string, label: string) {
    Button(label, { type: ButtonType.Capsule })
      .height(42)
      .padding({ left: 14, right: 14 })
      .fontSize(16)
      .fontWeight(this.selectedSite === id ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.selectedSite === id ? '#1769E0' : '#717680')
      .backgroundColor(this.selectedSite === id ? '#E7F0FF' : '#F3F5F8')
      .borderRadius(18)
      .onClick(() => this.selectedSite = id)
  }

  @Builder
  private buildSiteFilters() {
    Scroll() {
      Row({ space: 8 }) {
        this.siteFilter('', '全部')
        ForEach(this.sites, (site: NativeHomeSite) => {
          this.siteFilter(site.id, site.name)
        }, (site: NativeHomeSite) => site.id)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .height(48)
    .margin({ bottom: 10 })
    .padding({ left: 8, right: 8 })
    .borderRadius(24)
    .backgroundColor('#EAF0F4')
    .systemMaterial(this.glassMaterial())
  }

  @Builder
  private buildFollowControls() {
    Column({ space: 10 }) {
      Row({ space: 0 }) {
        Button('按状态', { type: ButtonType.Normal })
          .layoutWeight(1).height(52).fontSize(17)
          .fontColor(this.followMode === 0 ? '#2E6F99' : '#4D535C')
          .backgroundColor(this.followMode === 0 ? '#DCECF8' : Color.Transparent)
          .borderRadius(26).onClick(() => this.followMode = 0)
        Button('按平台', { type: ButtonType.Normal })
          .layoutWeight(1).height(52).fontSize(17)
          .fontColor(this.followMode === 1 ? '#2E6F99' : '#4D535C')
          .backgroundColor(this.followMode === 1 ? '#DCECF8' : Color.Transparent)
          .borderRadius(26).onClick(() => this.followMode = 1)
      }.width('100%').padding(4).borderRadius(28).backgroundColor('#F3F5F8')
      if (this.followMode === 0) {
        Row({ space: 8 }) {
          this.siteFilter('', '全部')
          this.siteFilter('live', '直播中')
          this.siteFilter('offline', '未开播')
        }.width('100%')
      } else {
        this.buildSiteFilters()
      }
    }.width('100%').margin({ bottom: 10 })
  }

  @Builder
  private buildContent() {
    Column() {
      this.buildHeader()
      if (this.selectedTab === 1) {
        this.buildFollowControls()
      } else if (this.selectedTab !== 0 && this.selectedTab !== 2 && this.sites.length > 0) {
        this.buildSiteFilters()
      }
      if (this.errorMessage.length > 0) {
        Row({ space: 8 }) {
          Text(this.errorMessage)
            .fontSize(12)
            .fontColor('#A45824')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Button('重试', { type: ButtonType.Normal })
            .fontSize(13)
            .fontColor('#1769E0')
            .height(32)
            .backgroundColor(Color.Transparent)
            .onClick(() => this.loadSnapshot(true, 0))
        }
        .width('100%')
        .margin({ bottom: 8 })
      }
      if (this.loading && this.recommendations.length === 0 && this.follows.length === 0 && this.histories.length === 0) {
        Column({ space: 12 }) {
          LoadingProgress().width(32).height(32).color('#1769E0')
          Text('加载中').fontSize(14).fontColor('#858B95')
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.selectedTab === 2) {
        this.buildCategories()
      } else if (this.selectedTab === 3) {
        this.buildMine()
      } else {
        this.buildRooms()
      }
    }
    .layoutWeight(1)
    .height('100%')
    .padding({ top: 10, left: 16, right: 16 })
    .backgroundColor('#FFFFFF')
  }

  @Builder
  private buildMine() {
    Scroll() {
      Column({ space: 0 }) {
        Row() {
          Image($r('app.media.icon'))
            .width(56)
            .height(56)
            .borderRadius(14)
            .margin({ right: 16 })
          Column({ space: 6 }) {
            Text('Simple Live').fontSize(28).fontWeight(FontWeight.Bold).fontColor('#20242B')
            Text('简简单单看直播').fontSize(18).fontColor('#5D6470')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(24).fontColor(['#626A76'])
        }.width('100%').padding(20).margin({ top: 12, bottom: 8 }).borderRadius(20).backgroundColor('#F5F6FA').onClick(() => this.navigate('about'))
        this.mineAction('观看记录', 'history', 'sys.symbol.clock_arrow_circlepath')
        this.mineAction('账号管理', 'accounts', 'sys.symbol.person_circle')
        this.mineAction('数据与同步', 'backup', 'sys.symbol.arrow_2_squarepath')
        this.mineAction('设置', 'settings', 'sys.symbol.gearshape')
        this.mineAction('清理缓存', 'cache', 'sys.symbol.trash')
        this.mineAction('帮助与排障', 'help', 'sys.symbol.questionmark_circle')
        this.mineAction('检查更新', 'update', 'sys.symbol.arrow_clockwise')
      }.width('100%')
    }.scrollable(ScrollDirection.Vertical).scrollBar(BarState.Off).layoutWeight(1)
  }

  @Builder
  private mineAction(label: string, destination: string, symbol: string = 'sys.symbol.chevron_right') {
    Button({ type: ButtonType.Normal }) {
      Row() {
        this.mineSymbol(destination)
        Text(label).fontSize(16).fontColor('#252A33').layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor(['#9299A3'])
      }.width('100%').padding({ left: 16, right: 16 })
    }.width('100%').height(72).backgroundColor(Color.Transparent).border({ width: { bottom: 0.5 }, color: '#E8EBF0' }).onClick(() => this.navigate(destination, this.selectedSite))
  }

  @Builder
  private mineSymbol(destination: string) {
    if (destination === 'history') {
      SymbolGlyph($r('sys.symbol.clock')).fontSize(26).fontColor(['#515862'])
    } else if (destination === 'accounts') {
      SymbolGlyph($r('sys.symbol.person')).fontSize(26).fontColor(['#515862'])
    } else if (destination === 'backup') {
      SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(26).fontColor(['#515862'])
    } else if (destination === 'settings') {
      SymbolGlyph($r('sys.symbol.gearshape')).fontSize(26).fontColor(['#515862'])
    } else if (destination === 'cache') {
      SymbolGlyph($r('sys.symbol.trash')).fontSize(26).fontColor(['#515862'])
    } else if (destination === 'help') {
      SymbolGlyph($r('sys.symbol.questionmark_circle')).fontSize(26).fontColor(['#515862'])
    } else {
      SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(26).fontColor(['#515862'])
    }
  }

  @Builder
  private buildCategories() {
    Scroll() {
      Column({ space: 14 }) {
        this.categorySection('网游', this.gameCategories)
        this.categorySection('手游', this.mobileCategories)
      }.width('100%')
    }.scrollable(ScrollDirection.Vertical).scrollBar(BarState.Off).layoutWeight(1).width('100%')
  }

  @Builder
  private categorySection(title: string, items: string[]) {
    Column({ space: 10 }) {
      Text(title).fontSize(26).fontWeight(FontWeight.Bold).fontColor('#20242B').width('100%')
      Grid() {
        ForEach(items, (label: string, index: number) => {
          GridItem() {
            Column({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.square_grid_2x2')).fontSize(34).fontColor(['#626A76'])
              Text(label).fontSize(16).fontColor('#252A33').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          }
          .height(128)
          .backgroundColor('#F7F8FB')
          .border({ width: 1, color: '#DDE1E8' })
          .borderRadius(18)
          .onClick(() => this.navigate('category', label))
          .accessibilityText(label)
        }, (label: string, index: number) => title + index.toString())
      }.columnsTemplate('1fr 1fr 1fr 1fr').columnsGap(10).rowsGap(10).width('100%')
    }.width('100%')
  }

  @Builder
  private buildRooms() {
    Row() {
      Text(this.selectedTab === 1 ? '关注的主播' : this.selectedTab === 3 ? '最近观看' : '正在直播')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor('#242830')
        .layoutWeight(1)
      Text(this.rooms().length.toString())
        .fontSize(12)
        .fontColor('#949BA5')
        .margin({ right: 8 })
      Button({ type: ButtonType.Circle }) {
        if (this.refreshing) {
          LoadingProgress().width(20).height(20).color('#1769E0')
        } else {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(18)
            .fontColor(['#747C88'])
        }
      }
      .width(32)
      .height(32)
      .backgroundColor(Color.Transparent)
      .enabled(!this.refreshing)
      .onClick(() => this.loadSnapshot(true, 0))
      .accessibilityText('刷新')
    }
    .width('100%')
    .height(38)
    .margin({ bottom: 8 })
    if (this.rooms().length === 0) {
      Column({ space: 12 }) {
        SymbolGlyph($r('sys.symbol.TV_tv'))
          .fontSize(40)
          .fontColor(['#B6BFCD'])
        Text(this.emptyTitle())
          .fontSize(15)
          .fontColor('#7C8490')
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      Refresh({ refreshing: $$this.refreshing }) {
        Grid() {
          ForEach(this.rooms(), (room: NativeHomeRoom) => {
            GridItem() {
              this.buildRoomCard(room)
            }
          }, (room: NativeHomeRoom) => room.siteId + ':' + room.roomId)
        }
        .columnsTemplate(this.columns())
        .columnsGap(12)
        .rowsGap(18)
        .width('100%')
        .height('100%')
        .padding({ bottom: 16 })
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => this.loadSnapshot(true, 0))
    }
  }

  @Builder
  private buildRoomCard(room: NativeHomeRoom) {
    Column({ space: 7 }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        if (room.coverUrl && room.coverUrl.length > 0) {
          Image(room.coverUrl)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.TV_tv'))
              .fontSize(28)
              .fontColor(['#A3AEC0'])
            Text(room.anchorName || this.siteName(room))
              .fontSize(12)
              .fontColor('#8894A6')
              .maxLines(1)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#EEF2F8')
        }
        Row() {
          Text(this.siteName(room))
            .fontSize(10)
            .fontColor(Color.White)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (room.viewerCount > 0) {
            Text(this.viewerLabel(room.viewerCount))
              .fontSize(10)
              .fontColor(Color.White)
          } else if (this.selectedTab === 1) {
            Text(room.isLive ? '直播中' : '未开播')
              .fontSize(10)
              .fontColor(Color.White)
          }
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor('#77000000')
      }
      .width('100%')
      .aspectRatio(1.6)
      .backgroundColor('#EEF2F8')
      .borderRadius(8)
      .clip(true)
      Text(room.title || room.anchorName || '直播间')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#232730')
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(room.anchorName || this.siteName(room))
        .fontSize(12)
        .fontColor('#858D99')
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .onClick(() => this.openRoom(room))
    .accessibilityText((room.title || room.anchorName) + '，' + this.siteName(room))
  }

  @Builder
  private bottomBarItems() {
    ForEach(this.tabs, (tab: string, index: number) => {
      Button({ type: ButtonType.Normal }) {
        Column({ space: 4 }) {
          this.tabSymbol(index, 23)
          Text(tab)
            .fontSize(11)
            .fontWeight(this.selectedTab === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selectedTab === index ? '#1769E0' : '#717680')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .borderRadius(20)
        .backgroundColor(this.selectedTab === index ? '#DCEBFF' : Color.Transparent)
      }
      .layoutWeight(1)
      .height(60)
      .backgroundColor(Color.Transparent)
      .onClick(() => this.changeTab(index))
      .accessibilityText(tab)
    })
  }

  @Builder
  private buildBottomBar() {
    if (this.glassEnabled()) {
      Row() {
        this.bottomBarItems()
      }
      .width('100%')
      .height(64)
      .margin({ left: 12, right: 12, bottom: 10 })
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .border({ width: 0.5, color: '#66FFFFFF' })
      .borderRadius(24)
      .systemMaterial(this.glassMaterial())
      .shadow({ radius: 18, color: '#26000000', offsetY: 6, offsetX: 0 })
    } else {
      Row() {
        this.bottomBarItems()
      }
      .width('100%')
      .height(64)
      .margin({ left: 12, right: 12, bottom: 10 })
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      .border({ width: 0.5, color: '#D8DCE2' })
      .borderRadius(24)
      .backgroundColor('#E8F0F2')
    }
  }
}



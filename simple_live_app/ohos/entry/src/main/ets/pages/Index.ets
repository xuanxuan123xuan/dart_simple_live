/*
* Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd.
* Licensed under the Apache License, Version 2.0 (the "License");
* you may not use this file except in compliance with the License.
* You may obtain a copy of the License at
*
*     http://www.apache.org/licenses/LICENSE-2.0
*
* Unless required by applicable law or agreed to in writing, software
* distributed under the License is distributed on an "AS IS" BASIS,
* WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
* See the License for the specific language governing permissions and
* limitations under the License.
*/

import common from '@ohos.app.ability.common';
import { FlutterPage } from '@ohos/flutter_ohos'
import { PipSurfaceRegistry } from 'video_player_ohos'

let storage = LocalStorage.getShared()
const EVENT_BACK_PRESS = 'EVENT_BACK_PRESS'

@Entry(storage)
@Component
struct Index {
  private context = getContext(this) as common.UIAbilityContext
  private pipSurfaceController: XComponentController = new XComponentController()
  @LocalStorageLink('viewId') viewId: string = "";

  @Builder
  startupLogo() {
    Image($r('app.media.start_window_icon'))
      .width('100%')
      .height('100%')
      .objectFit(ImageFit.None)
      .syncLoad(true)
      .backgroundColor($r('app.color.start_window_background'))
  }

  build() {
    Stack() {
      XComponent({
        id: 'simple_live_pip_surface',
        type: 'surface',
        controller: this.pipSurfaceController
      })
        .width('100%')
        .height('100%')
        .onLoad(() => {
          PipSurfaceRegistry.register(this.pipSurfaceController)
        })
      // 转屏时保留上一帧的尺寸和中心位置，避免将竖屏画面拉伸到横屏窗口。
      FlutterPage({
        viewId: this.viewId,
        splashScreenView: this.startupLogo,
        xComponentRenderFit: RenderFit.CENTER
      })
        .backgroundColor(Color.Black)
    }
  }

  aboutToDisappear(): void {
    PipSurfaceRegistry.unregister(this.pipSurfaceController)
  }

  onBackPress(): boolean {
    this.context.eventHub.emit(EVENT_BACK_PRESS)
    return true
  }
}
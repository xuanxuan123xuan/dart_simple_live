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
      // shouldPauseWhenInvisible stays off on purpose. The embedding layer also derives
      // "app paused" from an onVisibleAreaChange callback on the flutter host, and that
      // signal is sticky: the callback deduplicates on its own visibility flag, so a
      // transient zero-area report delivered during a foreground transition is never
      // undone. The engine then keeps receiving paused while the app is in the foreground,
      // re-enters aggressive resource reclaim, and stops presenting video frames - the
      // picture freezes a few seconds after returning to the app while audio keeps playing
      // and no buffering indicator appears. Background pause is unaffected: it is driven by
      // the ability's own onBackground/onForeground pair.
      FlutterPage({ viewId: this.viewId, shouldPauseWhenInvisible: false })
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
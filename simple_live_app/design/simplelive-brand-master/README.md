# Simple Live 品牌图标

- `simplelive-master-1024.*` 是满底图标，用于鸿蒙入口图标。
- `simplelive-rounded-transparent-1024.*` 是透明圆角图标，用于应用内品牌图像。

两套图标均保留 SVG 和 PNG。修改 [分层矢量素材](../simplelive-liquid-glass/) 后，从 `simple_live_app/` 运行以下命令。Node.js 需要能够加载 `sharp`。

```bash
node tool/generate_brand_masters.mjs
node tool/generate_primary_icons.mjs
```

第一条命令导出主图并更新应用内预览。第二条命令更新鸿蒙入口图标以及应用内浅色和深色图标。

import QtQuick

// backdrop must be a separate scene item, outside this material's subtree.
Item {
    id: surface

    property Item backdrop: null
    // Optional prefiltered copy of a PreserveAspectCrop wallpaper, with the same framing.
    property url fallbackBlurImage: ""
    property real radius: 18
    property real blurRadius: 3.4
    property real lensScale: 1.0
    // For panels over the wallpaper, cache the finished pixels while controls update.
    // Dialogs sampling live plots use the default dynamic path.
    property bool staticBackdrop: false
    property color tint: "#aaf2f8ff"

    function validSource(source: Item): bool {
        if (!source || !surface.Window.window || source.Window.window !== surface.Window.window)
            return false
        for (let p = surface; p; p = p.parent)
            if (p === source) return false
        for (let p = source; p; p = p.parent)
            if (p === surface) return false
        return true
    }

    // mapToItem also handles centered popups and scaled ancestors. Read their
    // geometry here so movement or resize invalidates the sourceRect binding.
    function validGeometry(item: Item): bool {
        for (let p = item; p; p = p.parent) {
            if (!isFinite(p.x + p.y + p.width + p.height + p.rotation + p.scale)
                    || p.scale === 0)
                return false
        }
        return true
    }

    Loader {
        anchors.fill: parent
        active: surface.GraphicsInfo.api === GraphicsInfo.Software && surface.visible
                && surface.fallbackBlurImage.toString() !== "" && surface.backdrop instanceof Image
                && surface.validSource(surface.backdrop)
        sourceComponent: Component {
            Canvas {
                id: photo
                readonly property Image wallpaper: surface.backdrop as Image
                readonly property url imageUrl: surface.fallbackBlurImage
                readonly property real magnification: Math.max(1, Math.min(1.2, surface.lensScale))
                readonly property real corner: Math.min(Math.max(0, surface.radius), width / 2, height / 2)
                readonly property rect photoBounds: {
                    if (!wallpaper || !surface.validGeometry(surface) || !surface.validGeometry(wallpaper))
                        return Qt.rect(0, 0, 0, 0)
                    const original = wallpaper.sourceSize
                    if (original.width <= 0 || original.height <= 0)
                        return Qt.rect(0, 0, 0, 0)
                    const zoom = Math.max(wallpaper.width / original.width, wallpaper.height / original.height)
                    const w = original.width * zoom
                    const h = original.height * zoom
                    const dx = wallpaper.width - w
                    const dy = wallpaper.height - h
                    const x = wallpaper.horizontalAlignment === Image.AlignLeft ? 0 :
                              wallpaper.horizontalAlignment === Image.AlignRight ? dx : dx / 2
                    const y = wallpaper.verticalAlignment === Image.AlignTop ? 0 :
                              wallpaper.verticalAlignment === Image.AlignBottom ? dy : dy / 2
                    return surface.mapFromItem(wallpaper, x, y, w, h)
                }
                onImageUrlChanged: if (available) loadImage(imageUrl)
                onAvailableChanged: if (available) loadImage(imageUrl)
                onImageLoaded: requestPaint()
                onPhotoBoundsChanged: requestPaint()
                onMagnificationChanged: requestPaint()
                onCornerChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (photoBounds.width <= 0 || photoBounds.height <= 0 || !isImageLoaded(imageUrl))
                        return
                    ctx.save()
                    ctx.beginPath()
                    ctx.roundedRect(0, 0, width, height, corner, corner)
                    ctx.clip()
                    ctx.translate(width / 2, height / 2)
                    ctx.scale(magnification, magnification)
                    ctx.translate(-width / 2, -height / 2)
                    ctx.drawImage(imageUrl, photoBounds.x, photoBounds.y, photoBounds.width, photoBounds.height)
                    ctx.restore()
                }
            }
        }
    }

    // The software scene graph cannot run the fragment shader. Sample only the
    // nominated sibling, so modal controls and this glass never enter the image.
    Loader {
        anchors.fill: parent
        active: surface.GraphicsInfo.api === GraphicsInfo.Software && surface.visible
                && width > 0 && height > 0 && surface.validSource(surface.backdrop)
                && surface.Window.window.visible && surface.Window.window.visibility !== Window.Minimized
                && !(surface.backdrop instanceof Image && surface.fallbackBlurImage.toString() !== "")
        sourceComponent: Component {
            Canvas {
                id: scenePhoto
                readonly property Item sourceItem: surface.backdrop
                readonly property real magnification: Math.max(1, Math.min(1.2, surface.lensScale))
                readonly property rect sourceBounds: {
                    if (!sourceItem || !surface.validGeometry(surface) || !surface.validGeometry(sourceItem))
                        return Qt.rect(0, 0, 0, 0)
                    return surface.mapFromItem(sourceItem, 0, 0, sourceItem.width, sourceItem.height)
                }
                // Canvas retains the image once it loads the grab's transient URL.
                property url frameUrl: ""
                property size frameSize: Qt.size(0, 0)
                property bool grabbing: false
                property bool alive: true
                function capture() {
                    const source = sourceItem
                    if (grabbing || !available || !source || !visible || !source.visible ||
                            source.width < 1 || source.height < 1) return
                    // Capture detail before filtering it: rendering fine stripes directly at
                    // the blur radius's reduced resolution produces a false low-frequency pattern.
                    const reduction = Math.max(1, source.width / 1920, source.height / 1200)
                    const size = Qt.size(Math.max(1, Math.ceil(source.width / reduction)),
                                         Math.max(1, Math.ceil(source.height / reduction)))
                    const dpr = scenePhoto.Screen.devicePixelRatio
                    grabbing = source.grabToImage(result => {
                        if (!scenePhoto || !scenePhoto.alive) return
                        scenePhoto.grabbing = false
                        if (source !== scenePhoto.sourceItem) { queueCapture.restart(); return }
                        if (scenePhoto.frameUrl.toString() !== "") scenePhoto.unloadImage(scenePhoto.frameUrl)
                        scenePhoto.frameSize = Qt.size(Math.round(size.width * dpr) / dpr,
                                                       Math.round(size.height * dpr) / dpr)
                        scenePhoto.frameUrl = result.url
                        scenePhoto.loadImage(result.url)
                        scenePhoto.requestPaint()
                    }, size)
                }
                Timer {
                    id: queueCapture
                    interval: 32
                    onTriggered: scenePhoto.capture()
                }
                Timer {
                    // Only dynamic, visible surfaces poll; static lenses move over one cached grab.
                    running: scenePhoto.visible && !surface.staticBackdrop && scenePhoto.available
                    interval: 300
                    repeat: true
                    onTriggered: scenePhoto.capture()
                }
                Connections {
                    target: scenePhoto.sourceItem
                    function onWidthChanged() { queueCapture.restart() }
                    function onHeightChanged() { queueCapture.restart() }
                    function onVisibleChanged() { queueCapture.restart() }
                }
                Connections {
                    target: surface
                    function onRadiusChanged() { scenePhoto.requestPaint() }
                    function onBlurRadiusChanged() { queueCapture.restart() }
                }
                Connections {
                    target: surface.Window.window
                    function onWidthChanged() { queueCapture.restart() }
                    function onHeightChanged() { queueCapture.restart() }
                }
                onAvailableChanged: if (available) queueCapture.restart()
                onSourceItemChanged: queueCapture.restart()
                onSourceBoundsChanged: requestPaint()
                Screen.onDevicePixelRatioChanged: queueCapture.restart()
                onMagnificationChanged: requestPaint()
                onImageLoaded: requestPaint()
                Component.onDestruction: alive = false
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (frameUrl.toString() === "" || !isImageLoaded(frameUrl) || frameSize.width <= 0 ||
                            frameSize.height <= 0 || sourceBounds.width <= 0 || sourceBounds.height <= 0)
                        return
                    const corner = Math.min(Math.max(0, surface.radius), width / 2, height / 2)
                    const b = sourceBounds
                    const d = Math.min(Math.max(0, surface.blurRadius) * 0.52, 12)
                    ctx.save()
                    ctx.beginPath()
                    ctx.roundedRect(0, 0, width, height, corner, corner)
                    ctx.clip()
                    ctx.translate(width / 2, height / 2)
                    ctx.scale(magnification, magnification)
                    ctx.translate(-width / 2, -height / 2)
                    // drawImage(url, x, y) honours the grab's native DPR. Map its
                    // logical extent with the painter instead of rescaling it as raw pixels.
                    const sx = b.width / frameSize.width, sy = b.height / frameSize.height
                    ctx.translate(b.x, b.y)
                    ctx.scale(sx, sy)
                    ctx.drawImage(frameUrl, 0, 0)
                    if (d >= 1) {
                        // Equal-weight samples distributed over a Gaussian disk avoid the
                        // repeated offsets that preserve periodic stripes in a four-tap blur.
                        const count = 24, goldenAngle = Math.PI * (3 - Math.sqrt(5))
                        for (let i = 0; i < count; ++i) {
                            const quantile = (i + 0.5) / count
                            const offset = d * Math.sqrt(-2 * Math.log(1 - quantile))
                            const angle = i * goldenAngle
                            ctx.globalAlpha = 1 / (i + 2)
                            ctx.drawImage(frameUrl, offset * Math.cos(angle) / sx, offset * Math.sin(angle) / sy)
                        }
                    }
                    ctx.restore()
                }
            }
        }
    }

    Rectangle {
        id: fallback
        anchors.fill: parent
        radius: Math.max(0, surface.radius)
        readonly property color tone: surface.tint
        readonly property bool dark: 0.2126 * tone.r + 0.7152 * tone.g + 0.0722 * tone.b < 0.45
        border.color: dark ? "#3dabc3ca" : "#7fc6d7df"
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.rgba(Math.min(1, fallback.tone.r + 0.06), Math.min(1, fallback.tone.g + 0.07),
                               Math.min(1, fallback.tone.b + 0.08), Math.min(0.96, 0.075 + 0.84 * fallback.tone.a))
            }
            GradientStop {
                position: 1
                color: Qt.rgba(0.94 * fallback.tone.r, 0.96 * fallback.tone.g, 0.98 * fallback.tone.b,
                               Math.min(0.97, 0.18 + 0.80 * fallback.tone.a))
            }
        }
        visible: !effectLoader.item || !effectLoader.item.compiled
        Loader {
            anchors.fill: parent
            active: fallback.visible && surface.visible && width > 2 && height > 2
            sourceComponent: Component {
                Canvas {
                    id: glint
                    readonly property real corner: Math.min(fallback.radius, width / 2, height / 2)
                    onCornerChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d")
                        c.clearRect(0, 0, width, height)
                        // A directional rim catches light on two opposing arcs.
                        const rim = c.createLinearGradient(0, 0, width, height)
                        rim.addColorStop(0, "rgba(246,255,255,0.75)")
                        rim.addColorStop(0.22, "rgba(182,227,255,0.34)")
                        rim.addColorStop(0.52, "rgba(102,162,197,0.03)")
                        rim.addColorStop(0.79, "rgba(17,41,58,0.28)")
                        rim.addColorStop(1, "rgba(205,240,255,0.55)")
                        c.save()
                        c.beginPath()
                        c.roundedRect(0.75, 0.75, width - 1.5, height - 1.5,
                                      Math.max(0, corner - 0.75), Math.max(0, corner - 0.75))
                        c.lineWidth = 1.35
                        c.strokeStyle = rim
                        c.stroke()
                        c.clip()
                        const sheen = c.createRadialGradient(width * 0.16, -height * 0.17, 0,
                                width * 0.16, -height * 0.17, Math.max(12, Math.min(width * 0.65, height * 1.4)))
                        sheen.addColorStop(0, "rgba(227,249,255,0.16)")
                        sheen.addColorStop(0.48, "rgba(202,236,250,0.055)")
                        sheen.addColorStop(1, "rgba(202,236,250,0)")
                        c.fillStyle = sheen
                        c.fillRect(0, 0, width, height)
                        c.restore()
                    }
                }
            }
        }
    }

    component GlassPass: ShaderEffect {
        property var source
        property var clearSource
        property real filterPass: 0
        property vector2d filterTexel: Qt.vector2d(0, 0)
        property real padding: 0
        readonly property real lensScale: surface.lensScale
        readonly property vector2d sizePx: Qt.vector2d(width, height)
        readonly property real blurPixels: Math.max(0, surface.blurRadius)
        readonly property real corner: Math.max(0, surface.radius)
        readonly property color dye: surface.tint
        fragmentShader: "qrc:/material/glass.frag.qsb"
    }

    // Each separable pass runs on the same reduced pixel grid. Sampling pairs of
    // adjacent texels at grid centres keeps single-pixel lines single-peaked.
    component FilterTexture: ShaderEffectSource {
        id: tap
        required property Item input
        required property int pass
        visible: false
        smooth: true
        sourceItem: GlassPass {
            width: tap.textureSize.width
            height: tap.textureSize.height
            visible: false
            source: tap.input
            clearSource: tap.input
            filterPass: tap.pass
            filterTexel: Qt.vector2d(1 / width, 1 / height)
        }
    }

    Loader {
        id: effectLoader
        anchors.fill: parent
        active: surface.visible && width > 0 && height > 0 && surface.validSource(surface.backdrop)
                && (surface.GraphicsInfo.api === GraphicsInfo.Direct3D11
                    || surface.GraphicsInfo.api === GraphicsInfo.Direct3D12
                    || surface.GraphicsInfo.api === GraphicsInfo.OpenGL
                    || surface.GraphicsInfo.api === GraphicsInfo.Vulkan
                    || surface.GraphicsInfo.api === GraphicsInfo.Metal)
        sourceComponent: Component {
            Item {
                id: stages
                readonly property bool compiled: finish.status === ShaderEffect.Compiled
                readonly property bool wide: surface.blurRadius > 4
                // Include adjoining scenery in the filter so the panel edges do not smear.
                readonly property real padding: Math.ceil(Math.max(12, surface.blurRadius * 1.65))
                readonly property size captureSize: Qt.size(Math.ceil(width + 2 * padding),
                                                            Math.ceil(height + 2 * padding))
                readonly property real reduction: Math.max(1, surface.blurRadius / 6)
                readonly property size filterSize: Qt.size(Math.ceil(captureSize.width / reduction),
                                                           Math.ceil(captureSize.height / reduction))
                ShaderEffectSource {
                    id: capture
                    visible: false
                    sourceItem: surface.backdrop
                    sourceRect: surface.validGeometry(surface) && surface.validGeometry(surface.backdrop)
                                && surface.backdrop
                                ? surface.mapToItem(surface.backdrop, -stages.padding, -stages.padding,
                                                    surface.width + 2 * stages.padding,
                                                    surface.height + 2 * stages.padding)
                                : Qt.rect(0, 0, 1, 1)
                    // The automatic size follows the window's effective DPR, including
                    // fractional scaling. Downsampling the full-resolution scene uses
                    // trilinear mip filtering; the final clear rim samples level zero.
                    mipmap: stages.wide
                    smooth: true
                }
                Loader {
                    id: blurStage
                    anchors.fill: parent
                    active: stages.wide
                    visible: false
                    sourceComponent: Component {
                        Item {
                            readonly property alias output: vertical
                            FilterTexture { id: reduced; input: capture; pass: 3; textureSize: stages.filterSize }
                            FilterTexture { id: across; input: reduced; pass: 1; textureSize: stages.filterSize }
                            FilterTexture { id: vertical; input: across; pass: 2; textureSize: stages.filterSize }
                        }
                    }
                }
                GlassPass {
                    id: finish
                    anchors.fill: parent
                    layer.enabled: surface.staticBackdrop
                    source: stages.wide && blurStage.item ? blurStage.item.output : capture
                    clearSource: capture
                    padding: stages.padding
                }
            }
        }
    }
}

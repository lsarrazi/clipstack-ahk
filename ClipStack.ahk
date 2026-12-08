#Requires AutoHotkey v2.0
#SingleInstance Force
#ClipboardTimeout 300

stack := []
stackSequence := -1
skippedEmptySequence := -1
copyRevision := 0
copyGesture := 0
lastPasted := 0
OnClipboardChange ClipboardChanged
try CaptureClipboard(false)

~$^c::BeginCopyPreview()

#HotIf NeedsPasteFallback()
$^v:: {
    PasteWithScript(true)
    KeyWait "v"
}
#HotIf

~$^v:: {
    sequence := ClipboardSequence()
    RememberPaste(sequence)
    SetTimer AdvanceStack.Bind(sequence), -100
    KeyWait "v"
}

$^+v::PasteWithScript(false)

NeedsPasteFallback() {
    global stack, lastPasted, skippedEmptySequence
    if !stack.Length && !IsObject(lastPasted)
        return false
    return ClipboardSequence() = skippedEmptySequence
        || (!stack.Length && !DllCall("User32\CountClipboardFormats", "UInt"))
}

PasteWithScript(pop) {
    global stack, stackSequence, lastPasted
    Critical "On"
    try {
        if NeedsPasteFallback() {
            entry := stack.Length ? stack[-1] : lastPasted
            A_Clipboard := entry.data
            stackSequence := ClipboardSequence()
        }
        sequence := ClipboardSequence()
        RememberPaste(sequence)
        SendInput "^v"
        if pop
            SetTimer AdvanceStack.Bind(sequence), -100
    } finally {
        Critical "Off"
    }
    if !pop
        try ShowStackPreview()
}

RememberPaste(sequence) {
    global stack, stackSequence, lastPasted
    if stack.Length && sequence = stackSequence
        lastPasted := stack[-1]
}

BeginCopyPreview() {
    global copyGesture, copyRevision
    if copyGesture
        return
    copyGesture := {revision: copyRevision, started: A_TickCount, pinned: false, changed: false}
    SetTimer WatchCopyPreview, 25
}

WatchCopyPreview() {
    global copyGesture, copyRevision
    gesture := copyGesture
    if copyRevision != gesture.revision
        gesture.changed := true
    if !GetKeyState("Ctrl") || !GetKeyState("c") {
        SetTimer WatchCopyPreview, 0
        copyGesture := 0
        if !gesture.changed || gesture.pinned
            try ShowStackPreview()
        return
    }

    if gesture.changed && gesture.pinned {
        gesture.pinned := false
        try ShowStackPreview()
    } else if !gesture.changed && !gesture.pinned && A_TickCount - gesture.started >= 80 {
        gesture.pinned := true
        try ShowStackPreview(true)
    }
}

ClipboardChanged(dataType) {
    if dataType
        try CaptureClipboard()
}

CaptureClipboard(show := true) {
    global stack, stackSequence, skippedEmptySequence, copyRevision
    Critical "On"
    try {
        sequence := ClipboardSequence()
        if sequence = stackSequence || sequence = skippedEmptySequence
            return
        rawText := A_Clipboard
        snapshot := ClipboardAll()
        if snapshot.Size <= 4 || sequence != ClipboardSequence()
            return
        if IsBlankCopy(snapshot, rawText) {
            skippedEmptySequence := sequence
            return
        }
        preview := ClipboardPreview(rawText)
        thumbnail := 0
        try thumbnail := CaptureThumbnail()
        if sequence != ClipboardSequence()
            return
        stack.Push({data: snapshot, preview: preview, color: NextStackColor(), thumbnail: thumbnail})
        stackSequence := sequence
        copyRevision += 1
    } finally {
        Critical "Off"
    }
    if show {
        try ShowStackPreview()
    }
}

AdvanceStack(sequence) {
    global stack, stackSequence
    Critical "On"
    try {
        if stack.Length && sequence = stackSequence && sequence = ClipboardSequence() {
            if stack.Length > 1 {
                ; Mark our own write before processing queued clipboard notifications.
                A_Clipboard := stack[-2].data
                stackSequence := ClipboardSequence()
            }
            stack.Pop()
        }
    } finally {
        Critical "Off"
    }
    try ShowStackPreview()
}

ClipboardSequence() {
    return DllCall("User32\GetClipboardSequenceNumber", "UInt")
}

IsBlankCopy(snapshot, rawText) {
    if !RegExMatch(rawText, "^\s*$")
        return false

    static chromiumFormat := DllCall("User32\RegisterClipboardFormatW", "Str", "Chromium Web Custom MIME Data Format", "UInt")
    static htmlFormat := DllCall("User32\RegisterClipboardFormatW", "Str", "HTML Format", "UInt")
    static sourceToken := DllCall("User32\RegisterClipboardFormatW", "Str", "Chromium internal source RFH token", "UInt")
    static sourceUrl := DllCall("User32\RegisterClipboardFormatW", "Str", "Chromium internal source URL", "UInt")
    hasText := false
    hasHtml := false
    emptyEditorSelection := false
    offset := 0
    while offset + 8 <= snapshot.Size {
        formatId := NumGet(snapshot, offset, "UInt")
        if !formatId
            break
        length := NumGet(snapshot, offset + 4, "UInt")
        offset += 8
        if length > snapshot.Size - offset
            return false

        switch formatId {
            case 1, 7, 13: ; CF_TEXT, CF_OEMTEXT, CF_UNICODETEXT
                hasText := true
            case 16, sourceToken, sourceUrl: ; Locale and Chromium provenance
                offset += length
                continue
            case htmlFormat:
                hasHtml := true
            case chromiumFormat:
                emptyEditorSelection := IsBlankVSCodeMetadata(snapshot.Ptr + offset, length, rawText = "")
                if !emptyEditorSelection
                    return false
            default:
                return false
        }
        offset += length
    }
    return emptyEditorSelection || (hasText && !hasHtml && rawText = "")
}

IsBlankVSCodeMetadata(data, size, noText) {
    ; A Chromium Pickle contains a header, then UTF-16 MIME type and value pairs.
    if size < 8
        return false
    end := 4 + NumGet(data, 0, "UInt")
    count := NumGet(data, 4, "UInt")
    if end > size || end < 8 || count > (end - 8) // 8
        return false

    offset := 8
    hasEditorMetadata := false
    fromEmptySelection := false
    Loop count {
        key := ReadMetadataString(data, end, &offset)
        value := ReadMetadataString(data, end, &offset)
        if !key || !value
            return false
        switch key.text {
            case "vscode-editor-data":
                hasEditorMetadata := !!RegExMatch(value.text, '"version"\s*:\s*1\b')
                fromEmptySelection := !!RegExMatch(value.text, '"isFromEmptySelection"\s*:\s*true\b')
            case "application/vnd.code.copymetadata":
                continue
            default:
                return false
        }
    }
    return hasEditorMetadata && (noText || fromEmptySelection)
}

ReadMetadataString(data, end, &offset) {
    if offset + 4 > end
        return 0
    length := NumGet(data, offset, "UInt")
    offset += 4
    bytes := (2 * length + 3) & ~3
    if bytes > end - offset
        return 0
    text := length ? StrGet(data + offset, length, "UTF-16") : ""
    offset += bytes
    return {text: text}
}

ClipboardPreview(rawText) {
    raw := Trim(rawText, "`r`n")
    lines := StrSplit(StrReplace(StrReplace(raw, "`r`n", "`n"), "`r", "`n"), "`n").Length
    text := Trim(RegExReplace(raw, "[\s\x00-\x1F]+", " "))
    if text = ""
        return {text: rawText = "" ? "Image ou autre format" : "Texte blanc", lineCount: 0}
    shortened := lines > 1 || StrLen(text) > 30
    return {text: shortened ? SubStr(text, 1, 25) "…" : text, lineCount: shortened ? lines : 0}
}

NextStackColor() {
    global stack
    static palette := ["8DD5FF", "C4ABFA", "89DAC2", "F2B98C", "F6A9C3", "D6D88E", "ABC0FF", "83D5E4"]
    static cursor := 0
    used := Map()
    Loop Min(stack.Length, 4)
        used[stack[stack.Length - A_Index + 1].color] := true
    loop {
        cursor := Mod(cursor, palette.Length) + 1
        color := palette[cursor]
    } until !used.Has(color)
    return color
}

class StackThumbnail {
    __New(handle, width, height) {
        this.handle := handle
        this.width := width
        this.height := height
    }

    __Delete() {
        DllCall("Gdi32\DeleteObject", "Ptr", this.handle)
    }
}

CaptureThumbnail() {
    static formatBitmap := 2
    if !DllCall("User32\IsClipboardFormatAvailable", "UInt", formatBitmap)
        return 0
    if !DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd)
        return 0
    try {
        original := DllCall("User32\GetClipboardData", "UInt", formatBitmap, "Ptr")
        info := Buffer(32, 0)
        if !original || !DllCall("Gdi32\GetObjectW", "Ptr", original, "Int", info.Size, "Ptr", info)
            return 0
        width := NumGet(info, 4, "Int")
        height := Abs(NumGet(info, 8, "Int"))
        if width <= 0 || height <= 0
            return 0
        factor := Min(32 / width, 20 / height)
        thumbWidth := Max(1, Round(width * factor))
        thumbHeight := Max(1, Round(height * factor))
        bitmap := DllCall("User32\CopyImage", "Ptr", original, "UInt", 0,
            "Int", thumbWidth, "Int", thumbHeight, "UInt", 0x2000, "Ptr")
        return bitmap ? StackThumbnail(bitmap, thumbWidth, thumbHeight) : 0
    } finally {
        DllCall("User32\CloseClipboard")
    }
}

ShowStackPreview(hold := false) {
    global stack, lastPasted
    static view := MakeStackPreview()
    static hidePanel := () => view.panel.Hide()
    panel := view.panel
    displayed := Min(stack.Length, view.rows.Length)
    view.count.Text := displayed < stack.Length ? displayed " / " stack.Length : stack.Length
    view.highlight.Visible := displayed > 0
    view.accent.Visible := displayed > 0
    if displayed {
        top := view.rows[displayed].top
        view.highlight.Move(8, top - 1)
        view.accent.Move(8, top + 4)
    }
    view.empty.Visible := !displayed
    view.empty.Text := IsObject(lastPasted) ? "Dernier collage disponible" : "Aucune copie"
    for index, row in view.rows {
        visible := index <= displayed
        row.marker.Visible := visible
        row.label.Visible := visible
        row.lineCount.Visible := false
        if !visible {
            row.image.Visible := false
            row.image.Value := ""
            continue
        }

        entry := stack[stack.Length - displayed + index]
        row.marker.SetFont("c" entry.color)
        row.label.Text := entry.thumbnail ? "Image" : entry.preview.text
        showCount := !entry.thumbnail && entry.preview.lineCount
        row.label.Move(entry.thumbnail ? 68 : 29, , showCount ? 147 : (entry.thumbnail ? 178 : 217))
        if showCount {
            lines := entry.preview.lineCount
            row.lineCount.Text := lines (lines = 1 ? " ligne" : " lignes")
            row.lineCount.Visible := true
        }
        if entry.thumbnail {
            thumb := entry.thumbnail
            row.image.Value := "HBITMAP:*" thumb.handle
            scale := A_ScreenDPI / 96
            row.image.Move(29 + Floor((32 - thumb.width / scale) / 2),
                row.top + Floor((24 - thumb.height / scale) / 2))
            row.image.Visible := true
        } else {
            row.image.Visible := false
            row.image.Value := ""
        }
    }

    monitor := DllCall("User32\MonitorFromWindow", "Ptr", WinExist("A"), "UInt", 1, "Ptr")
    info := Buffer(40, 0)
    NumPut("UInt", info.Size, info)
    if DllCall("User32\GetMonitorInfoW", "Ptr", monitor, "Ptr", info, "Int") {
        top := NumGet(info, 24, "Int")
        right := NumGet(info, 28, "Int")
    } else {
        MonitorGetWorkArea(, , &top, &right)
    }
    scale := A_ScreenDPI / 96
    x := right - Round(274 * scale)
    y := top + Round(14 * scale)
    height := 35 + 26 * Max(1, displayed)
    panel.Show("NA x" x " y" y " w260 h" height)
    SetTimer hidePanel, hold ? 0 : -1300
    return panel
}

MakeStackPreview() {
    panel := Gui("+AlwaysOnTop -Caption +ToolWindow +Disabled +E0x20 +E0x08000000", "Aperçu de la pile")
    panel.BackColor := "1E232C"
    panel.SetFont("s9 bold cEDF3FC", "Segoe UI")
    panel.AddText("x12 y9 w140 h18", "Pile")
    count := panel.AddText("x180 y9 w68 h18 Right", "")
    highlight := panel.AddText("x8 y29 w244 h24 Background344459 vcurrentRow", "")
    accent := panel.AddText("x8 y34 w2 h13 BackgroundA7CCFA", "")
    rows := []
    Loop 5 {
        top := 30 + (A_Index - 1) * 26
        panel.SetFont("s9 cE4EBF5", "Segoe UI")
        marker := panel.AddText("x12 y" (top + 3) " w13 h17 BackgroundTrans", "●")
        label := panel.AddText("x29 y" (top + 3) " w180 h18 +0x4080 BackgroundTrans vlabel" A_Index, "")
        image := panel.AddPicture("x29 y" top " vthumb" A_Index, "")
        panel.SetFont("s8 cABB9CC", "Segoe UI")
        lineCount := panel.AddText("x178 y" (top + 4) " w70 h16 Right BackgroundTrans vlines" A_Index, "")
        rows.Push({top: top, marker: marker, label: label, image: image, lineCount: lineCount})
    }
    panel.SetFont("s9 cABB9CC", "Segoe UI")
    empty := panel.AddText("x29 y33 w215 h18", "Aucune copie")
    return {panel: panel, count: count, rows: rows, empty: empty, highlight: highlight, accent: accent}
}

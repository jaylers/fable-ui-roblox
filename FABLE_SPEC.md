# Fable UI Roblox — Project Spec

> เอกสารนี้ส่งต่อให้ AI coding agent (Claude Code) พัฒนาต่อ
> อ่านทั้งไฟล์ก่อนเริ่มเขียนโค้ด ถ้าเจอจุดที่ spec ไม่ชัด ให้ถามก่อน อย่าเดาเอง

---

## 1. ภาพรวม

**Fable UI Roblox** (เรียกในโค้ดว่า `Fable`) คือ UI Framework สำหรับ Roblox
แนวคิดหลักเหมือน Fusion: **fine-grained reactivity** — ผูก property ของ Instance กับ state ตรงๆ
เมื่อ state เปลี่ยน จะแก้เฉพาะ property ที่ผูกไว้ ไม่มี virtual tree และไม่มี diff

```lua
local Fable = require(ReplicatedStorage.Fable)
```

### จุดขาย (ต้องทำให้ดีที่สุด)
1. **Responsive ในตัว** — ออกแบบด้วยพิกเซลบนจอ 1920×1080 ครั้งเดียว แล้วใช้ได้ทุกจอ (คอม แท็บเล็ต มือถือ คอนโซล) ไม่ยืด ไม่บีบ ไม่ล้น
2. **ประสิทธิภาพ** — UI ต้องไม่ทำให้เกมหน่วง เป้าหมายคือเร็วเท่า (หรือใกล้เคียง) UI ที่เขียนด้วยมือแบบธรรมดา

### ขอบเขตเฟสแรก (Phase 1)
- ทำ **แกนกลาง (core) เท่านั้น** + ระบบ responsive
- **ไม่ทำ** ชุด component สำเร็จรูป (Button, Dialog ฯลฯ) และระบบธีม — จะทำในเฟสหลัง
- **ไม่ทำ** server state sync ในเฟสนี้ (เป็นตัวเลือกในอนาคต)

---

## 2. Tech Stack และเครื่องมือ

| เรื่อง | ใช้ |
|---|---|
| ภาษา | Luau, ทุกไฟล์ขึ้นต้นด้วย `--!strict` |
| Sync เข้า Studio | Rojo |
| Package manager | Wally (dev dependencies เท่านั้น — ตัว Fable ต้องไม่มี runtime dependency) |
| Formatter | StyLua |
| Linter | Selene |
| Type check | luau-lsp |
| Test | Jest-Lua หรือ TestEZ (เลือกตัวเดียว ใช้ให้สม่ำเสมอ) |
| Tool manager | Rokit (หรือ Aftman) สำหรับติดตั้ง rojo / wally / stylua / selene |

---

## 3. โครงสร้างโฟลเดอร์

```
fable/
├── src/
│   ├── init.luau            -- export API สาธารณะทั้งหมด
│   ├── Types.luau           -- type ที่ใช้ร่วมกัน
│   ├── Core/
│   │   ├── Scope.luau       -- ระบบ cleanup
│   │   ├── Value.luau
│   │   ├── Computed.luau
│   │   ├── Observer.luau
│   │   ├── Scheduler.luau   -- batching การอัปเดต
│   │   └── Dependency.luau  -- dependency tracking
│   ├── Instances/
│   │   ├── New.luau
│   │   ├── Hydrate.luau
│   │   ├── Children.luau
│   │   ├── OnEvent.luau
│   │   ├── OnChange.luau
│   │   └── Ref.luau
│   ├── Animation/
│   │   ├── Tween.luau
│   │   ├── Spring.luau
│   │   ├── AnimationLoop.luau  -- loop เดียวสำหรับทุก animation
│   │   └── Lerp.luau
│   ├── Lists/
│   │   └── ForEach.luau
│   └── Responsive/
│       ├── Screen.luau      -- ขนาดจอ, device, safe area
│       ├── Scale.luau       -- คำนวณ UIScale
│       └── Breakpoint.luau
├── tests/
├── examples/                -- place ตัวอย่างสำหรับทดสอบใน Studio
├── docs/
├── default.project.json
├── wally.toml
├── selene.toml
├── stylua.toml
└── README.md
```

---

## 4. API ของแกนกลาง

### 4.1 Scope (cleanup) — หัวใจกัน memory leak
ทุกอย่างที่สร้าง listener / connection ต้องผูกกับ scope และถูกล้างเมื่อ scope ถูก destroy

```lua
local scope = Fable.scoped()          -- สร้าง scope ใหม่
local count = scope:Value(0)          -- ทุก constructor เรียกผ่าน scope ได้
scope:destroy()                       -- ล้างทุกอย่างใน scope

-- Instance ที่สร้างด้วย New จะ destroy scope ของตัวเองเมื่อ Instance.Destroying
```

ข้อกำหนด:
- ทุก `Value`, `Computed`, `Observer`, `Tween`, `Spring`, `ForEach` และ connection ต้องถูกล้างได้ผ่าน scope
- `ForEach` ต้องสร้าง sub-scope ให้แต่ละ item และ destroy เมื่อ item ถูกลบ
- หลัง destroy แล้ว ถ้าใครเรียกใช้ object นั้น → `warn` ชัดเจน (ไม่ crash เงียบ)

### 4.2 Value
```lua
local coins = scope:Value(100)
coins:get()        -- อ่าน (ถูก track ถ้าอยู่ใน Computed)
coins:set(200)     -- ตั้งค่า (ไม่ทำอะไรถ้าค่าเท่าเดิม)
Fable.peek(coins)  -- อ่านโดยไม่ track dependency, รับค่าธรรมดาได้ด้วย
```
- ใช้ `==` เปรียบเทียบ ถ้าเป็น table ต้อง clone ก่อน set (ระบุใน docs)

### 4.3 Computed
```lua
local label = scope:Computed(function(use)
    return `เงิน: {use(coins)}`
end)
```
- dependency tracking แบบอัตโนมัติผ่านฟังก์ชัน `use` (ชัดเจนกว่า global capture)
- คำนวณใหม่เฉพาะเมื่อ dependency เปลี่ยน และแจ้งต่อเฉพาะเมื่อผลลัพธ์เปลี่ยน
- **lazy**: ถ้าไม่มีใครฟังอยู่ ไม่ต้องคำนวณ
- error ใน callback → `warn` พร้อมชื่อ/ตำแหน่ง แล้วคงค่าเดิมไว้

### 4.4 Observer
```lua
scope:Observer(coins):onChange(function() ... end)  -- คืนฟังก์ชัน disconnect
```

### 4.5 New / Hydrate
```lua
scope:New "TextButton" {
    Size = UDim2.fromOffset(200, 50),
    Text = label,                                  -- ผูกกับ state ได้
    [Fable.OnEvent "Activated"] = function() end,
    [Fable.OnChange "AbsoluteSize"] = function(size) end,
    [Fable.Ref] = buttonRef,                       -- เก็บ reference
    [Fable.Children] = {
        scope:New "UICorner" { CornerRadius = UDim.new(0, 12) },
    },
}

Fable.Hydrate(existingInstance) { ... }  -- ใช้กับ UI ที่วางไว้ใน Studio แล้ว
```
- ตั้ง `Parent` เป็นอย่างสุดท้ายเสมอ (ลดการ replicate/re-layout)
- property ที่ไม่มีจริง → error ที่บอกชื่อ class และชื่อ property ชัดเจน
- `Children` รับได้: Instance, array, dictionary (key = Name), state ที่คืน Instance/array, `ForEach`

### 4.6 Tween / Spring
```lua
local pos = scope:Tween(targetState, TweenInfo.new(0.3, Enum.EasingStyle.Quad))
local scaleSpring = scope:Spring(targetState, 25, 0.8)  -- speed, damping
```
- รองรับ: number, UDim, UDim2, Vector2, Vector3, Color3, CFrame (ทำ lerp เองสำหรับ type ที่ไม่มี `:Lerp`)
- **ทุก animation ใช้ loop เดียวร่วมกัน** (`AnimationLoop` บน `RunService.RenderStepped`) และ loop หยุดเองเมื่อไม่มี animation ที่กำลังเล่น
- easing ใช้ `TweenService:GetValue`

### 4.7 ForEach
```lua
scope:ForEach(itemsState, function(use, scope, key, value)
    return scope:New "Frame" { ... }
end)
```
- เพิ่ม/ลบ เฉพาะ key ที่เปลี่ยน ไม่สร้างใหม่ทั้งลิสต์
- ถ้า value ของ key เดิมเปลี่ยน → ส่งค่าใหม่เข้าไปเป็น state ให้ item อัปเดตตัวเอง (ไม่ destroy แล้วสร้างใหม่)

---

## 5. ระบบ Responsive (จุดขายหลัก)

### เป้าหมาย
คนใช้เขียนขนาดเป็น **พิกเซล (Offset) โดยอิงจอ 1920×1080** แล้ว Fable ทำให้ใช้ได้ทุกจอ

### 5.1 Fable.Screen — state ของจอ (อัปเดตเฉพาะตอนจอเปลี่ยน)
```lua
Fable.Screen.Size        -- Vector2, จาก workspace.CurrentCamera.ViewportSize
Fable.Screen.Device      -- "Phone" | "Tablet" | "Desktop" | "Console"
Fable.Screen.Orientation -- "Landscape" | "Portrait"
Fable.Screen.SafeInsets  -- ขอบที่ต้องหลบ (รอยบาก, แถบเมนู Roblox)
```
- ฟัง `Camera:GetPropertyChangedSignal("ViewportSize")` และรองรับกรณี CurrentCamera เปลี่ยน
- แยก device จากขนาดจอ + `UserInputService.TouchEnabled` / `GamepadEnabled` (ห้ามดูจากขนาดจออย่างเดียว)
- **ห้ามคำนวณทุกเฟรม**

### 5.2 Auto Scale
```lua
local gui = Fable.ResponsiveGui {
    ReferenceSize = Vector2.new(1920, 1080), -- ค่าเริ่มต้น
    MinScale = 0.5,
    MaxScale = 1.5,
    [Fable.Children] = { ... },
}
```
- สร้าง `ScreenGui` + `UIScale` ให้อัตโนมัติ
- สูตรพื้นฐาน: `scale = clamp(min(vw / refW, vh / refH), MinScale, MaxScale)`
- ปรับตาม device ได้ เช่น มือถือมี min scale สูงกว่า เพื่อให้ตัวหนังสืออ่านออกและปุ่มใหญ่พอให้นิ้วกด (แนะนำปุ่มไม่เล็กกว่า ~44 พิกเซลจริงบนจอ)
- ตั้ง `ScreenGui.ScreenInsets` ให้เหมาะสม (เช่น `DeviceSafeInsets`) เพื่อหลบรอยบากและ topbar
- ต้องคงสัดส่วนเสมอ — ห้ามยืดหรือบีบ

### 5.3 Breakpoint — ค่าต่างกันตามอุปกรณ์
```lua
Size = Fable.Breakpoint {
    Phone = UDim2.fromOffset(700, 500),
    Tablet = UDim2.fromOffset(800, 560),
    Desktop = UDim2.fromOffset(900, 640),
    -- key ที่ไม่ได้ระบุ → ใช้ค่าของ breakpoint ที่ใกล้ที่สุด
}
```
- คืนค่าเป็น state จึงผูกกับ property ไหนก็ได้ (ขนาด, จำนวนคอลัมน์, TextSize ฯลฯ)

### 5.4 เกณฑ์ผ่าน (ต้องทดสอบด้วย Device Emulator ของ Studio)
UI ตัวอย่าง (หน้าต่าง inventory 900×640 พร้อม grid) ต้อง:
- ไม่ล้นจอ ไม่ยืด ไม่บีบ บน: 1920×1080, 1366×768, iPad, iPhone (มีรอยบาก) แนวนอน, Android จอยาว
- ไม่ทับรอยบากและแถบเมนู Roblox
- ตัวหนังสืออ่านออกบนมือถือ

---

## 6. ข้อกำหนดด้านประสิทธิภาพ (บังคับ)

1. **แก้เฉพาะจุดที่เปลี่ยน** — ห้ามสร้าง Instance ใหม่เพื่ออัปเดตค่า
2. **ตัดงานซ้ำ** — ค่าเท่าเดิม = ไม่ทำอะไร, Computed ไม่คำนวณถ้า dependency ไม่เปลี่ยน
3. **Batching** — state เปลี่ยนหลายครั้งติดกัน ให้รวมแล้ว apply ลง Instance ครั้งเดียว (ผ่าน `Scheduler` ด้วย `task.defer` หรือกลไกที่เหมาะสม) ต้องรักษาความถูกต้องของลำดับ dependency (ไม่มี glitch ค่ากลางทาง)
4. **Animation loop เดียว** — ห้ามแต่ละ Tween/Spring connect RenderStepped เอง
5. **ไม่มี memory leak** — ทุก connection/listener ต้องถูกล้างผ่าน scope
6. **Responsive ไม่กินแรง** — คำนวณใหม่เฉพาะตอนจอเปลี่ยน
7. **หลีกเลี่ยง allocation ใน hot path** (เช่น การสร้าง table/closure ทุกครั้งที่ state เปลี่ยน)

### Benchmark ที่ต้องมี (ใน `tests/` หรือ `examples/`)
- อัปเดต state 10,000 ครั้ง → วัดเวลา เทียบกับการตั้ง property ตรงๆ
- ลิสต์ 500 items เพิ่ม/ลบ/เรียงใหม่ → วัดเวลาและนับ Instance ที่ถูกสร้าง
- 200 Tween พร้อมกัน → ตรวจใน MicroProfiler ว่าใช้ loop เดียว
- สร้างแล้ว destroy UI 1,000 รอบ → หน่วยความจำต้องไม่โตขึ้น (ตรวจว่า listener ถูกล้างหมด)

---

## 7. ข้อกำหนดการเขียนโค้ด

- `--!strict` ทุกไฟล์ และ export type ที่ดีให้คนใช้ได้ autocomplete
- ชื่อ API สาธารณะ: PascalCase สำหรับ constructor (`Value`, `New`), camelCase สำหรับ method (`get`, `set`, `destroy`)
- ข้อความ error/warn ขึ้นต้นด้วย `[Fable]` และบอกวิธีแก้
- ห้ามใช้ `getfenv`, `setfenv`, `loadstring`, `require(assetId)`
- ไม่มี runtime dependency ภายนอก — Fable ต้องเป็น ModuleScript ชุดเดียวที่ลากใส่เกมแล้วใช้ได้
- ทุก public API ต้องมี doc comment และมี test

---

## 8. ลำดับการทำงาน (Milestones)

ทำทีละขั้น แต่ละขั้นต้องมี test ผ่านก่อนไปขั้นต่อไป

1. **Setup** — โครงโปรเจกต์, Rojo, Wally, StyLua, Selene, test runner ทำงานได้
2. **Reactive core** — Scope, Value, Computed, Observer, peek, Scheduler + test
3. **Instances** — New, Hydrate, Children, OnEvent, OnChange, Ref + test
4. **Animation** — AnimationLoop, Tween, Spring, Lerp + test
5. **Lists** — ForEach + test
6. **Responsive** — Screen, ResponsiveGui (auto scale), Breakpoint, safe area + ทดสอบใน Device Emulator
7. **Benchmark + profiling** — ตามข้อ 6 ปรับจนผ่าน
8. **Examples + Docs** — ตัวอย่าง inventory แบบ responsive, README, เอกสาร API
9. **Release** — build ไฟล์ `.rbxm`, เผยแพร่ใน Wally

---

## 9. นอกขอบเขต Phase 1 (อย่าเพิ่งทำ)

- ชุด component สำเร็จรูป (Button, Dialog, Inventory ฯลฯ)
- ระบบธีม (`Fable.setTheme`)
- Server state sync อัตโนมัติ
- ปลั๊กอินดีบักใน Studio
- เอกสารภาษาไทยฉบับเต็ม (README เขียนได้ทั้งไทยและอังกฤษ)

ทั้งหมดนี้เป็นแผนเฟสถัดไป — ออกแบบ core ให้ต่อยอดไปทางนี้ได้ แต่อย่าลงมือทำ

---

## 10. วิธีทำงานกับเจ้าของโปรเจกต์

- ก่อนเริ่มแต่ละ milestone ให้สรุปแผนสั้นๆ แล้วรอการยืนยัน
- ถ้าต้องเลือกระหว่างความง่ายในการใช้กับประสิทธิภาพ ให้เสนอทางเลือกพร้อมข้อดีข้อเสีย อย่าตัดสินใจเอง
- ถ้า API ใน spec นี้ขัดกับข้อจำกัดของ Roblox ให้แจ้งและเสนอทางแก้
- เจ้าของโปรเจกต์สื่อสารภาษาไทย

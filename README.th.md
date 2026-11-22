# Fable UI Roblox

**UI framework แบบ fine-grained reactive สำหรับ Roblox (Luau) ที่มี responsive scaling ในตัว** ผูก property กับ state
แล้วเมื่อ state เปลี่ยน จะเขียนใหม่เฉพาะ property นั้น ไม่มี virtual tree และไม่ต้อง diff

[English](README.md) | ไทย

```lua check
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped() -- เป็นเจ้าของทุกอย่างข้างล่าง scope:destroy() ล้างให้หมด
local clicks = scope:Value(0)

scope:New "ScreenGui" {
	Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	[Fable.Children] = {
		scope:New "TextButton" {
			Size = UDim2.fromOffset(240, 60),
			Text = scope:Computed(function(use)
				return `Clicked {use(clicks)} times` -- ตามค่า `clicks`
			end),
			[Fable.OnEvent "Activated"] = function()
				clicks:set(clicks:get() + 1)
			end,
		},
	},
}
```

## ทำไมต้อง Fable

* **Responsive ในตัว** ออกแบบครั้งเดียวบน canvas 1920x1080 (`scope:ResponsiveGui`) กำหนดขนาดตัวหนังสือและปุ่มเป็นพิกเซลจริง
  (`scope:Px`) และเปลี่ยน layout ตามอุปกรณ์ (`scope:Breakpoint`) หน้าต่าง inventory ตัวอย่างผ่านการทดสอบบนอุปกรณ์จำลอง 9 แบบ
  ตั้งแต่จอ 1920x1080 ถึงมือถือ ไม่ล้นจอ ตัวหนังสือไม่เล็กกว่า 12 px และปุ่มไม่เล็กกว่า 44 px ดู [คู่มือ responsive](docs/responsive-guide.md)
  (เอกสารนี้เป็นภาษาอังกฤษ)
* **เร็ว และวัดจริง** ตัวเลขจาก Roblox Studio บนเครื่อง M1 Pro เทียบกับโค้ดที่เขียนมือทำงานเดียวกัน ([หน้าเต็ม](docs/performance.md)):
  * การอัปเดต state ช้ากว่าเขียน property เองประมาณ 0.43 ไมโครวินาที: 1.02 เท่าสำหรับ property ที่เขียนแพงอย่าง `Text`
    และประมาณ 2 เท่าสำหรับ property ที่ถูกที่สุด (`Rotation`, `Size`) ซึ่งการเขียนทั้งหมดใช้เวลาไม่ถึงไมโครวินาที
  * เปลี่ยนค่าหลายครั้งในเฟรมเดียวจะเขียนแค่ครั้งเดียว เร็วกว่าเขียนทุกครั้ง 3-4 เท่า และ 150 เท่าสำหรับ `Text`
  * ลิสต์ 500 ช่อง (เพิ่ม ลบ เรียงใหม่) ช้ากว่า loop เขียนมือ 0.85-1.48 เท่า และไม่สร้าง Instance ใหม่ถ้าเปลี่ยนแค่ค่า
  * Animation 200 ตัวใช้ loop เดียว (ใน MicroProfiler เห็น scope เดียวต่อเฟรม)
  * สร้างแล้วลบ UI 1,000 รอบไม่มีอะไรค้าง และรันต่อเนื่อง 30 นาทีกับ 500 ช่องที่ขยับตลอด memory คงที่
* **ไม่มี leak โดยโครงสร้าง** ทุกอย่างสร้างผ่าน scope และ `scope:destroy()` ลบทุก Instance, binding และ connection
* **ไม่มี dependency ตอนรัน** เป็น ModuleScript ชุดเดียว เน้นฝั่ง client และ type เข้มงวด (`--!strict`)

เฟส 1 ทำเฉพาะแกนกลางกับ UI แบบ responsive ยังไม่มีชุด component สำเร็จรูป (Button, Dialog ฯลฯ) ไม่มีระบบธีม และไม่มี server state sync
อาจทำในอนาคต

## ติดตั้ง

Fable คือ ModuleScript ชื่อ `Fable` ใน `ReplicatedStorage` มี 2 วิธี (ขั้นตอนละเอียดใน [getting-started.md](docs/getting-started.md)
ซึ่งเป็นภาษาอังกฤษ):

* **ลากไฟล์เข้า Studio:** insert ไฟล์ `Fable.rbxm` แล้วย้าย ModuleScript `Fable` ไปไว้ใน ReplicatedStorage ระหว่างที่ยังไม่มี release
  ให้สร้างไฟล์เองด้วย `rojo build default.project.json -o Fable.rbxm`
* **Rojo / Wally:** map โฟลเดอร์ `src/` เข้าเป็น `ReplicatedStorage.Fable` ใน Rojo project ส่วนแพ็กเกจ Wally (`jaylers/fable`)
  จะมีพร้อม release แรก

## เริ่มใช้งาน ทีละขั้น

1. ติดตั้งตามด้านบน
2. สร้าง LocalScript ใน `StarterPlayer > StarterPlayerScripts` แล้ววางโค้ดตัวอย่างบนสุดของหน้านี้ (ต้องมี `Fable` ใน ReplicatedStorage)
3. กด Play จะเห็นปุ่มที่นับจำนวนครั้งที่กด
4. ที่เห็น: `scope:Value(0)` คือ state, `scope:Computed(...)` คำนวณข้อความจาก state โดยอ่านผ่าน `use(clicks)` ซึ่งเป็นตัวบอกว่า
   ข้อความนี้ขึ้นกับ `clicks` เมื่อ `clicks:set(...)` ข้อความจะถูกเขียนใหม่ และไม่มีอย่างอื่นถูกแตะ
5. เมื่อหน้าจอนั้นหมดหน้าที่ เรียก `scope:destroy()`

## เรียนรู้ต่อ

เอกสารส่วนใหญ่เป็นภาษาอังกฤษ:

| | |
|---|---|
| [Getting started](docs/getting-started.md) | ติดตั้งและสร้าง UI แรกที่ตาม state |
| [API reference](docs/api.md) | ทุกฟังก์ชัน พร้อมตัวอย่างที่ตรวจด้วยเครื่องทุกครั้ง |
| [Responsive guide](docs/responsive-guide.md) | `ResponsiveGui`, `Px`, `Breakpoint` ใช้ตัวไหนเมื่อไหร่ |
| [Examples](examples/README.md) | Hello counter, หน้าต่าง animation, inventory แบบ responsive, ทดสอบ 500 ช่อง |
| เจาะลึก | [core reactivity](docs/core-reactivity.md), [instances](docs/instances.md), [lists](docs/lists.md), [animation](docs/animation.md), [responsive](docs/responsive.md), [performance](docs/performance.md), [known issues](docs/known-issues.md) |

## สถานะ

เฟส 1 ครบแล้ว เวอร์ชัน 0.1.0 เตรียมพร้อม release (ดู [CHANGELOG.md](CHANGELOG.md) และ [docs/releasing.md](docs/releasing.md)) สเปกอยู่ใน [FABLE_SPEC.md](FABLE_SPEC.md)

## สำหรับผู้พัฒนา

```bash
rokit install              # rojo, wally, stylua, selene, luau-lsp, lune
wally install              # dev dependencies (Jest-Lua) ลงใน DevPackages/
rojo sourcemap dev.project.json -o sourcemap.json
```

> Apple Silicon: Wally 0.3.2 ไม่มี binary arm64 บน macOS ทำให้ `rokit install` ติดตั้งไม่ได้ (ต้องใช้ Rosetta)
> ให้ build เองครั้งเดียวด้วย
> `cargo install --git https://github.com/UpliftGames/wally --tag v0.3.2 --locked wally`
> และให้ `~/.cargo/bin` มาก่อน `~/.rokit/bin` ใน PATH

ไฟล์ช่วยที่ generate เอง (git ไม่เก็บ):

```bash
selene generate-roblox-std
curl -sSfLO https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
```

### ตรวจโค้ด

```bash
stylua --check src tests scripts examples
selene src tests scripts examples
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src tests examples
lune run scripts/check-docs     # รันโค้ดตัวอย่างในเอกสาร
```

### ทดสอบ

- แกนกลาง: `lune run scripts/run-tests`
- Micro-benchmark ของแกนกลาง (Lune): `lune run scripts/bench`
- ทดสอบทั้งหมดในเอนจินจริง: sync โค้ดเข้า place ทดสอบด้วย Rojo (`rojo serve dev.project.json` + Rojo plugin) แล้วรัน
  `scripts/studio/run-tests.luau` ด้วยเครื่องมือ `execute_luau` ของ Roblox_Studio MCP รายละเอียดใน [docs/testing.md](docs/testing.md)

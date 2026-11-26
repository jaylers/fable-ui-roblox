--!strict
--[=[
	Internal. Applies a property table to an Instance (shared by `New` and `Hydrate`).

	Order of work: defaults (New only) -> properties (bound ones get a Binding) -> events ->
	children -> Ref -> `Parent` last, so the finished tree is attached in one go.

	Every Instance gets its own child scope ("inner") that holds its bindings, connections
	and (for New) the Instance itself. It is destroyed when the Instance's `Destroying` fires
	or when the parent scope is destroyed, whichever comes first.
]=]

local Binding = require(script.Parent.Binding)
local Children = require(script.Parent.Children)
local Debug = require(script.Parent.Parent.Core.Debug)
local Defaults = require(script.Parent.Defaults)
local Dependency = require(script.Parent.Parent.Core.Dependency)

local Hydrate = {}

-- Small cleanup objects (each has a `destroy` method so a scope can own it).
local ownerMethods = {}
local ownerMetatable = { __index = ownerMethods }

-- The owner object of every Instance made by `scope:New` (weak: it does not keep Instances alive), so that
-- Children can tell an owner which owned Instances were put into its Instance (`kids` below).
local owners: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any

local function unlinkOwner(owner: any)
	local kids = owner.inKids
	if kids ~= nil then
		owner.inKids = nil
		kids[owner] = nil
	end
end

local function releaseChildren(owner: any, parent: Instance?)
	local kids = owner.kids
	if kids == nil then
		return
	end
	owner.kids = nil
	for kid in kids do
		kid.inKids = nil
		local child = kid.instance
		-- Parent can also change outside Fable. Only destroy children still under this owner.
		if parent ~= nil and child ~= nil and child.Parent == parent then
			kid:destroy()
		end
	end
end

function ownerMethods.destroy(self: any)
	local instance = self.instance
	if instance then
		self.instance = nil
		unlinkOwner(self)
		-- Bottom-up cleanup avoids repeated engine Destroy calls for the same Instance.
		releaseChildren(self, instance)
		instance:Destroy()
	end
end

--[=[
	Internal (for tests): how many owned child Instances `parent`'s owner is tracking.
]=]
function Hydrate._kidCount(parent: Instance): number
	local owner = owners[parent]
	local count = 0
	if owner ~= nil and owner.kids ~= nil then
		for _ in owner.kids do
			count += 1
		end
	end
	return count
end

local connectionMethods = {}
local connectionMetatable = { __index = connectionMethods }
function connectionMethods.destroy(self: any)
	local connection = self.connection
	if connection then
		self.connection = nil
		-- The engine drops every connection of an Instance when it is destroyed, and a scope destroys
		-- the owner of an Instance after its connections: no need to Disconnect each one first.
		if not self.dropped then
			connection:Disconnect()
		end
		Debug.stats.connections -= 1
	end
end

local refMethods = {}
local refMetatable = { __index = refMethods }
function refMethods.destroy(self: any)
	local ref = self.ref
	if ref and not ref._dead and ref._value == self.instance then
		ref:set(nil)
	end
	self.ref = nil
	self.instance = nil
end

local function updateOwnerParent(child: Instance)
	local childOwner = owners[child]
	if childOwner == nil or childOwner.instance == nil then
		return
	end
	local parent = child.Parent
	local parentOwner = if parent ~= nil then owners[parent] else nil
	unlinkOwner(childOwner)
	if parentOwner ~= nil and parentOwner.instance ~= nil then
		local kids = parentOwner.kids
		if kids == nil then
			kids = {}
			parentOwner.kids = kids
		end
		kids[childOwner] = true
		childOwner.inKids = kids
	end
end
Children.updateOwnerParent = updateOwnerParent

local function trackConnection(inner: any, connection: any)
	Debug.stats.connections += 1
	-- `_owned`: the Instance is destroyed with this scope (see Hydrate.apply), after its connections.
	table.insert(
		inner,
		setmetatable(
			{ connection = connection, dropped = rawget(inner, "_owned") },
			connectionMetatable
		)
	)
end

--[=[
	Engine errors can carry a multi-line traceback in some environments; the first line is
	the message.
]=]
local function firstLine(err: any): string
	return string.match(tostring(err), "^[^\n]*") or ""
end

local function getMember(instance: any, name: string): any
	return instance[name]
end

-- The engine only accepts a TextSize up to 100. Sizes that come from `Fable.Px` can be larger on a small
-- screen, so a bigger one is clamped (with a warning, once) rather than failing.
local MAX_TEXT_SIZE = 100
local warnedTextSize = false

local function setMember(instance: any, name: string, value: any)
	if name == "TextSize" and type(value) == "number" and value > MAX_TEXT_SIZE then
		if not warnedTextSize then
			warnedTextSize = true
			Debug.warn(
				`TextSize {value} is above the engine's limit of {MAX_TEXT_SIZE}, so {MAX_TEXT_SIZE} is used. `
					.. "With scope:Px on a small screen, ask for a smaller text size or use a layout "
					.. "for that device. (This warning is shown once.)"
			)
		end
		value = MAX_TEXT_SIZE
	end
	instance[name] = value
	if name == "Parent" then
		updateOwnerParent(instance)
	end
end

--[=[
	Sets a property, throwing a descriptive error if that fails.
]=]
local function setChecked(instance: Instance, className: string, name: string, value: any)
	local ok, err = (pcall :: any)(setMember, instance, name, value)
	if ok then
		return
	end
	-- Why did it fail: an unknown property, or a bad value?
	if not pcall(getMember, instance, name) then
		error(
			`[Fable] '{name}' is not a property of {className}. `
				.. "Check the spelling (property names are case-sensitive) and the class.",
			0
		)
	end
	error(
		`[Fable] Could not set {className}.{name} to a {typeof(value)} value: {firstLine(err)}`,
		0
	)
end

--[=[
	Binding apply function for a bound property: runs on later updates, so it only warns.
]=]
local function applyBoundProperty(binding: any, value: any)
	Debug.stats.writes += 1
	local ok, err = (pcall :: any)(setMember, binding._a, binding._b, value)
	if not ok then
		Debug.warn(
			`Could not update {binding._c}.{binding._b} to a {typeof(value)} value: {firstLine(err)}`
		)
	end
end

local function setProperty(
	inner: any,
	instance: Instance,
	className: string,
	name: string,
	value: any
)
	if type(value) == "table" and value._isState then
		setChecked(instance, className, name, Dependency.peek(value))
		Binding.new(inner, value, applyBoundProperty, instance, name, className)
	else
		setChecked(instance, className, name, value)
	end
end

local function connectEvent(
	inner: any,
	instance: Instance,
	className: string,
	name: string,
	handler: any
)
	if type(handler) ~= "function" then
		error(`[Fable] The value for Fable.OnEvent "{name}" must be a function`, 0)
	end
	local ok, signal = pcall(getMember, instance, name)
	if not ok or typeof(signal) ~= "RBXScriptSignal" then
		error(
			`[Fable] '{name}' is not an event of {className}. Check the spelling and the class.`,
			0
		)
	end
	trackConnection(inner, signal:Connect(handler))
end

local function connectChange(
	inner: any,
	instance: Instance,
	className: string,
	name: string,
	handler: any
)
	if type(handler) ~= "function" then
		error(`[Fable] The value for Fable.OnChange "{name}" must be a function`, 0)
	end
	if not pcall(getMember, instance, name) then
		error(
			`[Fable] '{name}' is not a property of {className}. Check the spelling and the class.`,
			0
		)
	end
	local signal = instance:GetPropertyChangedSignal(name)
	trackConnection(
		inner,
		signal:Connect(function()
			handler((instance :: any)[name])
		end)
	)
end

local function build(inner: any, instance: Instance, className: string, props: any, owned: boolean)
	if owned then
		local defaults = Defaults[className]
		if defaults then
			for name, value in defaults do
				if props[name] == nil then
					setChecked(instance, className, name, value)
				end
			end
		end
	end

	local childrenValue, refValue, parentValue = nil, nil, nil
	for key, value in props do
		local keyType = type(key)
		if keyType == "string" then
			if key == "Parent" then
				parentValue = value
			else
				if key == "LayoutOrder" then
					-- The user chose it, so the automatic order in Fable.Children leaves it alone.
					Children.markUserOrder(instance)
				end
				setProperty(inner, instance, className, key, value)
			end
		elseif keyType == "table" then
			local kind = key.kind
			if kind == "OnEvent" then
				connectEvent(inner, instance, className, key.name, value)
			elseif kind == "OnChange" then
				connectChange(inner, instance, className, key.name, value)
			elseif kind == "Ref" then
				refValue = value
			elseif kind == "Children" then
				childrenValue = value
			else
				error(
					"[Fable] Unknown special key in a property table. Use Fable.OnEvent, "
						.. "Fable.OnChange, Fable.Ref or Fable.Children.",
					0
				)
			end
		else
			error(
				`[Fable] Property table keys must be property names or Fable keys, got {keyType}`,
				0
			)
		end
	end

	if childrenValue ~= nil then
		Children.attach(inner, instance, childrenValue)
	end

	if refValue ~= nil then
		if type(refValue) ~= "table" or type(refValue.set) ~= "function" then
			error("[Fable] Fable.Ref expects a Value, for example scope:Value(nil)", 0)
		end
		refValue:set(instance)
		table.insert(inner, setmetatable({ ref = refValue, instance = instance }, refMetatable))
	end

	if parentValue ~= nil then
		setProperty(inner, instance, className, "Parent", parentValue)
	end
end

--[=[
	Applies `props` to `instance`. With `owned` the Instance is destroyed together with
	its scope; otherwise only the bindings and connections are cleaned up.
]=]
function Hydrate.apply(scope: any, instance: Instance, props: any, owned: boolean): Instance
	if rawget(scope, "_destroying") then
		Debug.warnDead(scope, "Scope", if owned then "New" else "Hydrate")
		if owned then
			instance:Destroy()
		end
		return instance
	end
	if type(props) ~= "table" then
		error('[Fable] Expected a property table: scope:New "Frame" { ... }', 3)
	end
	local className = instance.ClassName
	local inner = scope:_inner(true)
	if owned then
		inner._owned = true
	end

	-- Registered first, so it is cleaned up last: bindings and connections go before the
	-- Instance itself is destroyed.
	local owner: any = nil
	if owned then
		owner = setmetatable({ instance = instance }, ownerMetatable)
		owners[instance] = owner
		table.insert(inner, owner)
	end

	local ok, err = pcall(function()
		trackConnection(
			inner,
			instance.Destroying:Connect(function()
				if owner then
					owner.instance = nil
					unlinkOwner(owner)
					releaseChildren(owner, nil)
				end
				inner:destroy()
			end)
		)
		build(inner, instance, className, props, owned)
	end)
	if not ok then
		inner:destroy()
		error(err, 0)
	end
	return instance
end

--[=[
	`scope:Hydrate(existingInstance) { ... }`: like New for an Instance that already exists.
	It never destroys the Instance and applies no defaults.
]=]
function Hydrate.new(scope: any, instance: Instance): (props: any) -> Instance
	if typeof(instance) ~= "Instance" then
		error(`[Fable] scope:Hydrate expects an Instance, got {typeof(instance)}`, 2)
	end
	return function(props: any): Instance
		return Hydrate.apply(scope, instance, props, false)
	end
end

return Hydrate

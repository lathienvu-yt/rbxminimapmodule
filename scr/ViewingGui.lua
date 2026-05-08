local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

local LOCAL_PLAYER = Players.LocalPlayer
local ROOT_GUI = script.Parent

local SETTINGS = {
	TeamMode = "pvp",
	MapCenter = Vector3.new(-120.81, 0, -160.231),
	MiniMapScale = 1.5,
	FullMapScale = 0.25,
	MinZoom = 0.75,
	MaxZoom = 3,
	RenderDistance = 300,
	UpdateRate = 20,
	PingDuration = 5,
	PingCooldown = 2,
	ShowPingOwner = true,
	ShowEnemyArrows = true,
	ShowObjectiveBlips = true,
	ObjectiveTags = {"MinimapBlip", "Objective", "CapturePoint", "BombSite", "Extraction"},
	MapCenterRefreshRate = 1,
}

local miniMap = ROOT_GUI:WaitForChild("MiniMapV3")
local legacyMap = ROOT_GUI:FindFirstChild("MiniMapV2")
local miniFrame = miniMap:WaitForChild("MapFrame") :: ViewportFrame
local mapArrow = miniFrame:WaitForChild("MapArrow")
local localArrow = mapArrow:WaitForChild("LocalArrow") :: ImageLabel
local directionFrame = mapArrow:WaitForChild("PlrDirection")
local directionImage = directionFrame:WaitForChild("PlrDirection") :: ImageLabel
local deathImage = mapArrow:WaitForChild("DeathImage") :: ImageLabel
local fullFrame = ROOT_GUI:WaitForChild("Frame"):WaitForChild("FullMapFrame") :: ViewportFrame

local placeMarkersRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PlaceMarkers") :: RemoteEvent

miniMap.Visible = true
if legacyMap then
	legacyMap.Visible = false
end
fullFrame.Visible = false
miniFrame.Active = true
fullFrame.Active = true
localArrow.Visible = true
directionImage.Visible = true
deathImage.Visible = false

local miniCamera = Instance.new("Camera")
miniCamera.Name = "MinimapCamera"
miniCamera.CameraType = Enum.CameraType.Scriptable
miniCamera.FieldOfView = 10
miniCamera.Parent = miniFrame
miniFrame.CurrentCamera = miniCamera

local fullCamera = Instance.new("Camera")
fullCamera.Name = "FullMapCamera"
fullCamera.CameraType = Enum.CameraType.Scriptable
fullCamera.FieldOfView = 10
fullCamera.Parent = fullFrame
fullFrame.CurrentCamera = fullCamera

local arrowsFolder = Instance.new("Folder")
arrowsFolder.Name = "PlayerArrows"
arrowsFolder.Parent = mapArrow

local fullOverlay = Instance.new("Frame")
fullOverlay.Name = "FullMapOverlay"
fullOverlay.BackgroundTransparency = 1
fullOverlay.Size = UDim2.fromScale(1, 1)
fullOverlay.ZIndex = 50
fullOverlay.Parent = fullFrame

local fullArrowsFolder = Instance.new("Folder")
fullArrowsFolder.Name = "PlayerArrows"
fullArrowsFolder.Parent = fullOverlay

local pingFolderMini = Instance.new("Folder")
pingFolderMini.Name = "PingBlips"
pingFolderMini.Parent = mapArrow

local pingFolderFull = Instance.new("Folder")
pingFolderFull.Name = "PingBlips"
pingFolderFull.Parent = fullOverlay

local objectiveFolderMini = Instance.new("Folder")
objectiveFolderMini.Name = "ObjectiveBlips"
objectiveFolderMini.Parent = mapArrow

local objectiveFolderFull = Instance.new("Folder")
objectiveFolderFull.Name = "ObjectiveBlips"
objectiveFolderFull.Parent = fullOverlay

local trackedMini: {[Instance]: Instance} = {}
local trackedFull: {[Instance]: Instance} = {}
local playerArrows: {[Player]: {mini: ImageLabel, full: ImageLabel}} = {}
local objectiveBlips: {[Instance]: {mini: GuiObject, full: GuiObject}} = {}
local activePings: {{worldPosition: Vector3, mini: GuiObject, full: GuiObject, expiresAt: number}} = {}
local connections: {RBXScriptConnection} = {}
local character: Model? = nil
local humanoid: Humanoid? = nil
local rootPart: BasePart? = nil
local mapOpen = false
local potatoMode = false
local zoom = 1
local hoveringMini = false
local hoveringFull = false
local lastPingTime = 0
local cloneAccumulator = 0
local mapCenterAccumulator = 0
local fullLocalArrow: ImageLabel? = nil

local northIndicator = Instance.new("TextLabel")
northIndicator.Name = "NorthIndicator"
northIndicator.BackgroundTransparency = 1
northIndicator.Size = UDim2.fromOffset(20, 20)
northIndicator.Position = UDim2.new(0.5, 0, 0, 5)
northIndicator.AnchorPoint = Vector2.new(0.5, 0)
northIndicator.Text = "N"
northIndicator.TextColor3 = Color3.fromRGB(255, 255, 255)
northIndicator.Font = Enum.Font.SourceSansBold
northIndicator.TextSize = 14
northIndicator.ZIndex = 101
northIndicator.Parent = miniFrame

local function addConnection(connection: RBXScriptConnection)
	table.insert(connections, connection)
	return connection
end

local function configureFullMapFrame()
	local container = fullFrame.Parent
	if container and container:IsA("GuiObject") then
		container.AnchorPoint = Vector2.new(0.5, 0.5)
		container.Position = UDim2.fromScale(0.5, 0.5)
		container.Size = UDim2.fromScale(1, 1)
		container.BackgroundTransparency = 1
	end

	fullFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	fullFrame.Position = UDim2.fromScale(0.5, 0.5)
	fullFrame.Size = UDim2.fromScale(1, 1)
	fullFrame.SizeConstraint = Enum.SizeConstraint.RelativeYY

	local aspectRatio = fullFrame:FindFirstChildOfClass("UIAspectRatioConstraint")
	if not aspectRatio then
		aspectRatio = Instance.new("UIAspectRatioConstraint")
		aspectRatio.Parent = fullFrame
	end
	aspectRatio.AspectRatio = 1
	aspectRatio.DominantAxis = Enum.DominantAxis.Height
end

configureFullMapFrame()

local function getCharacterRoot(plr: Player): BasePart?
	local char = plr.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function bindCharacter(newCharacter: Model)
	character = newCharacter
	humanoid = newCharacter:WaitForChild("Humanoid", 10) :: Humanoid?
	rootPart = newCharacter:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	localArrow.Visible = rootPart ~= nil
	deathImage.Visible = false

	if humanoid then
		addConnection(humanoid.Died:Connect(function()
			localArrow.Visible = false
			deathImage.Visible = true
		end))
	end
end

local function colorForPlayer(target: Player): Color3
	local defaultColor = Color3.fromRGB(210, 210, 210)
	if SETTINGS.TeamMode == "pvp" then
		if LOCAL_PLAYER.Team ~= nil and target.Team ~= nil then
			return LOCAL_PLAYER.Team == target.Team and Color3.fromRGB(85, 170, 255) or Color3.fromRGB(255, 64, 64)
		end
	elseif target.Team and target.Team.TeamColor then
		return target.Team.TeamColor.Color
	end
	return defaultColor
end

local function getWorldPosition(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	end
	if inst:IsA("Model") then
		local part = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
		return part and part.Position or nil
	end
	local adornee = inst:FindFirstChildWhichIsA("BasePart", true)
	return adornee and adornee.Position or nil
end

local function getBoundsForInstance(inst: Instance): (Vector3?, Vector3?)
	if inst:IsA("BasePart") then
		return inst.Position, inst.Size
	end

	if inst:IsA("Model") then
		local ok, cframe, size = pcall(function()
			return inst:GetBoundingBox()
		end)
		if ok then
			return cframe.Position, size
		end
	end

	return nil, nil
end

local function isPartRelevant(inst: Instance): boolean
	if not inst:IsA("BasePart") then
		return false
	end
	if inst.Transparency >= 0.95 and not inst.CanCollide then
		return false
	end
	local name = inst.Name:lower()
	if name:find("shard") or name:find("shatter") or name:find("marker") or name:find("spawn") then
		return false
	end
	return true
end

local function calculateMapBounds(container: Instance?): (Vector3?, Vector3?)
	if not container then
		return nil, nil
	end

	local playableArea = container:FindFirstChild("PlayableArea", true)
	if playableArea and playableArea:IsA("BasePart") then
		return playableArea.Position, playableArea.Size
	end
	if not playableArea then
		for _, tagged in ipairs(CollectionService:GetTagged("PlayableArea")) do
			if tagged:IsDescendantOf(container) then
				playableArea = tagged
				break
			end
		end
	end

	if playableArea and playableArea:IsA("BasePart") then
		return playableArea.Position, playableArea.Size
	end

	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	local foundBounds = false

	local function include(inst: Instance)
		if not isPartRelevant(inst) then
			return
		end
		
		local position, size = getBoundsForInstance(inst)
		if not position or not size then
			return
		end

		local half = size * 0.5
		minX = math.min(minX, position.X - half.X)
		minY = math.min(minY, position.Y - half.Y)
		minZ = math.min(minZ, position.Z - half.Z)
		maxX = math.max(maxX, position.X + half.X)
		maxY = math.max(maxY, position.Y + half.Y)
		maxZ = math.max(maxZ, position.Z + half.Z)
		foundBounds = true
	end

	for _, child in ipairs(container:GetChildren()) do
		include(child)
		for _, descendant in ipairs(child:GetDescendants()) do
			include(descendant)
		end
	end

	if not foundBounds then
		return nil, nil
	end

	local center = Vector3.new((minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5)
	local size = Vector3.new(maxX - minX, maxY - minY, maxZ - minZ)
	return center, size
end

local function refreshMapCenter()
	local center, size = calculateMapBounds(Workspace:FindFirstChild("ActiveMap"))

	if not center or not size then
		center, size = calculateMapBounds(ReplicatedStorage:FindFirstChild("ActiveMinimap"))
	end

	if center and size then
		SETTINGS.MapCenter = center
		
		local maxDim = math.max(size.X, size.Z)
		if maxDim > 10 then
			local frameSize = fullFrame.AbsoluteSize.X
			if frameSize <= 0 then
				frameSize = 500
			end
			SETTINGS.FullMapScale = (frameSize * 0.9) / maxDim
		end
		
		local arrowSize = math.clamp(5000 / maxDim, 15, 35)
		if fullLocalArrow then
			fullLocalArrow.Size = UDim2.fromOffset(arrowSize, arrowSize)
		end
		for _, arrows in pairs(playerArrows) do
			if arrows.full then
				arrows.full.Size = UDim2.fromOffset(arrowSize, arrowSize)
			end
		end
	end
end

local function worldToMini(worldPos: Vector3): UDim2
	local root = rootPart
	if not root then
		return UDim2.fromScale(0.5, 0.5)
	end
	local offset = worldPos - root.Position
	local scale = SETTINGS.MiniMapScale * zoom
	local maxX = miniFrame.AbsoluteSize.X * 0.5
	local maxY = miniFrame.AbsoluteSize.Y * 0.5
	local pixelX = math.clamp(offset.Z * scale, -maxX, maxX)
	local pixelY = math.clamp(-offset.X * scale, -maxY, maxY)
	return UDim2.new(0.5, pixelX, 0.5, pixelY)
end

local function worldToFull(worldPos: Vector3): UDim2
	local offset = worldPos - SETTINGS.MapCenter
	return UDim2.new(0.5, offset.Z * SETTINGS.FullMapScale * zoom, 0.5, -offset.X * SETTINGS.FullMapScale * zoom)
end

local function screenToWorld(screenPos: Vector2, frame: GuiObject, useFullMap: boolean): Vector3?
	local size = frame.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then
		return nil
	end

	local rel = screenPos - frame.AbsolutePosition
	local centered = rel - (size * 0.5)
	local scale = (useFullMap and SETTINGS.FullMapScale or SETTINGS.MiniMapScale) * zoom
	if scale <= 0 then
		return nil
	end

	local origin = useFullMap and SETTINGS.MapCenter or (rootPart and rootPart.Position)
	if not origin then
		return nil
	end

	return Vector3.new(origin.X - centered.Y / scale, origin.Y, origin.Z + centered.X / scale)
end

local function createBlip(parent: Instance, color: Color3, size: number, name: string): Frame
	local blip = Instance.new("Frame")
	blip.Name = name
	blip.AnchorPoint = Vector2.new(0.5, 0.5)
	blip.Size = UDim2.fromOffset(size, size)
	blip.BackgroundColor3 = color
	blip.BorderSizePixel = 0
	blip.ZIndex = 80
	blip.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = blip

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(15, 15, 15)
	stroke.Thickness = 1
	stroke.Parent = blip

	return blip
end

local function removePing(index: number)
	local ping = activePings[index]
	if not ping then
		return
	end
	if ping.mini and ping.mini.Parent then
		ping.mini:Destroy()
	end
	if ping.full and ping.full.Parent then
		ping.full:Destroy()
	end
	table.remove(activePings, index)
end

local function showPing(fromPlayer: Player, worldPosition: Vector3)
	local color = fromPlayer == LOCAL_PLAYER and Color3.fromRGB(255, 235, 80) or colorForPlayer(fromPlayer)
	local miniPing = createBlip(pingFolderMini, color, 10, "Ping")
	local fullPing = createBlip(pingFolderFull, color, 12, "Ping")
	miniPing.Position = worldToMini(worldPosition)
	fullPing.Position = worldToFull(worldPosition)
	miniPing.Visible = not mapOpen
	fullPing.Visible = mapOpen

	if SETTINGS.ShowPingOwner then
		local label = Instance.new("TextLabel")
		label.Name = "PingOwner"
		label.BackgroundTransparency = 1
		label.AnchorPoint = Vector2.new(0, 0.5)
		label.Position = UDim2.new(0.5, 10, 0.5, 0)
		label.Size = UDim2.fromOffset(100, 16)
		label.Font = Enum.Font.SourceSansBold
		label.Text = fromPlayer.DisplayName
		label.TextColor3 = color
		label.TextStrokeTransparency = 0.5
		label.TextSize = 12
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.ZIndex = 81
		label.Parent = fullPing
	end

	table.insert(activePings, {
		worldPosition = worldPosition,
		mini = miniPing,
		full = fullPing,
		expiresAt = os.clock() + SETTINGS.PingDuration,
	})
end

local function updatePings()
	local now = os.clock()
	for i = #activePings, 1, -1 do
		local ping = activePings[i]
		if now >= ping.expiresAt or not ping.mini.Parent or not ping.full.Parent then
			removePing(i)
		else
			ping.mini.Position = worldToMini(ping.worldPosition)
			ping.full.Position = worldToFull(ping.worldPosition)
			ping.mini.Visible = not mapOpen and not potatoMode
			ping.full.Visible = mapOpen and not potatoMode
		end
	end
end

local function trySendPing(useFullMap: boolean)
	local now = os.clock()
	if now - lastPingTime < SETTINGS.PingCooldown then
		return
	end

	local mouse = UserInputService:GetMouseLocation()
	local targetFrame = useFullMap and fullFrame or miniFrame
	local worldPos = screenToWorld(mouse, targetFrame, useFullMap)
	if not worldPos then
		return
	end

	lastPingTime = now
	placeMarkersRemote:FireServer(worldPos, "Minimap")
end

local function removeTracked(original: Instance)
	local miniClone = trackedMini[original]
	if miniClone then
		miniClone:Destroy()
		trackedMini[original] = nil
	end

	local fullClone = trackedFull[original]
	if fullClone then
		fullClone:Destroy()
		trackedFull[original] = nil
	end
end

local function prepareClone(original: Instance, clone: Instance, parent: Instance, tableRef: {[Instance]: Instance})
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
		end
	end

	if clone:IsA("BasePart") then
		clone.Anchored = true
		clone.CanCollide = false
		clone.CanTouch = false
		clone.CanQuery = false
		clone.CastShadow = false
	elseif clone:IsA("Model") then
		local originalRoot = original:IsA("Model") and (original.PrimaryPart or original:FindFirstChildWhichIsA("BasePart")) or nil
		local cloneRoot = originalRoot and clone:FindFirstChild(originalRoot.Name, true)
		if originalRoot and cloneRoot and cloneRoot:IsA("BasePart") then
			original.PrimaryPart = originalRoot
			clone.PrimaryPart = cloneRoot
		end
	end

	clone.Parent = parent
	tableRef[original] = clone
end

local function cloneAndTrack(original: Instance)
	if trackedMini[original] or trackedFull[original] then
		return
	end
	if not original:IsA("BasePart") and not original:IsA("Model") then
		return
	end
	if original:IsDescendantOf(character or Instance.new("Folder")) then
		return
	end

	local miniClone = original:Clone()
	prepareClone(original, miniClone, miniFrame, trackedMini)

	local fullClone = original:Clone()
	prepareClone(original, fullClone, fullFrame, trackedFull)
end

local function watchFolder(folder: Instance?)
	if not folder then
		return
	end
	for _, child in ipairs(folder:GetChildren()) do
		cloneAndTrack(child)
	end
	addConnection(folder.ChildAdded:Connect(cloneAndTrack))
	addConnection(folder.ChildRemoved:Connect(removeTracked))
end

local function updateTrackedClones()
	for original, clone in pairs(trackedMini) do
		if not original.Parent then
			removeTracked(original)
		elseif original:IsA("BasePart") and clone:IsA("BasePart") then
			clone.CFrame = original.CFrame
		elseif original:IsA("Model") and clone:IsA("Model") then
			local originalRoot = original.PrimaryPart or original:FindFirstChildWhichIsA("BasePart")
			if originalRoot then
				local cloneRoot = clone.PrimaryPart or clone:FindFirstChild(originalRoot.Name, true)
				if cloneRoot and cloneRoot:IsA("BasePart") then
					original.PrimaryPart = originalRoot
					clone.PrimaryPart = cloneRoot
					clone:PivotTo(original:GetPivot())
				end
			end
		end
	end

	for original, clone in pairs(trackedFull) do
		if not original.Parent then
			removeTracked(original)
		elseif original:IsA("BasePart") and clone:IsA("BasePart") then
			clone.CFrame = original.CFrame
		elseif original:IsA("Model") and clone:IsA("Model") then
			clone:PivotTo(original:GetPivot())
		end
	end
end

fullLocalArrow = localArrow:Clone()
fullLocalArrow.Name = "FullLocalArrow"
fullLocalArrow.Visible = false
fullLocalArrow.Parent = fullArrowsFolder

local function createArrowForPlayer(plr: Player)
	if plr == LOCAL_PLAYER or playerArrows[plr] then
		return
	end

	local miniArrow = localArrow:Clone()
	miniArrow.Name = plr.Name .. "Arrow"
	miniArrow.Visible = false
	miniArrow.ImageColor3 = colorForPlayer(plr)
	miniArrow.Parent = arrowsFolder

	local fullArrow = localArrow:Clone()
	fullArrow.Name = plr.Name .. "FullArrow"
	fullArrow.Visible = false
	fullArrow.ImageColor3 = colorForPlayer(plr)
	fullArrow.Parent = fullArrowsFolder

	playerArrows[plr] = {
		mini = miniArrow,
		full = fullArrow,
	}
end

local function removeArrowForPlayer(plr: Player)
	local arrows = playerArrows[plr]
	if arrows then
		arrows.mini:Destroy()
		arrows.full:Destroy()
		playerArrows[plr] = nil
	end
end

local function shouldShowPlayer(plr: Player): boolean
	if potatoMode then
		return false
	end
	if not SETTINGS.ShowEnemyArrows and LOCAL_PLAYER.Team ~= nil and plr.Team ~= LOCAL_PLAYER.Team then
		return false
	end
	return true
end

local function updatePlayerArrows()
	local root = rootPart
	if not root then
		return
	end

	local maxX = miniFrame.AbsoluteSize.X * 0.5
	local maxY = miniFrame.AbsoluteSize.Y * 0.5
	local fadeMargin = 20

	fullLocalArrow.Rotation = -root.Orientation.Y - 90
	fullLocalArrow.Position = worldToFull(root.Position)
	fullLocalArrow.Visible = mapOpen and not potatoMode
	fullLocalArrow.ImageTransparency = 0

	for plr, arrows in pairs(playerArrows) do
		local targetRoot = getCharacterRoot(plr)
		if targetRoot and shouldShowPlayer(plr) then
			local offset = targetRoot.Position - root.Position
			local scale = SETTINGS.MiniMapScale * zoom
			local pixelX = offset.Z * scale
			local pixelY = -offset.X * scale
			local clampedX = math.clamp(pixelX, -maxX, maxX)
			local clampedY = math.clamp(pixelY, -maxY, maxY)
			local visibleDistance = offset.Magnitude <= SETTINGS.RenderDistance or mapOpen

			arrows.mini.Position = UDim2.new(0.5, clampedX, 0.5, clampedY)
			arrows.mini.Rotation = -targetRoot.Orientation.Y - 90
			arrows.mini.ImageColor3 = colorForPlayer(plr)
			arrows.mini.Visible = visibleDistance and not mapOpen

			local edgeAmount = math.max(
				(math.abs(pixelX) - (maxX - fadeMargin)) / fadeMargin,
				(math.abs(pixelY) - (maxY - fadeMargin)) / fadeMargin
			)
			arrows.mini.ImageTransparency = math.clamp(edgeAmount, 0, 0.75)

			arrows.full.Position = worldToFull(targetRoot.Position)
			arrows.full.Rotation = -targetRoot.Orientation.Y - 90
			arrows.full.ImageColor3 = colorForPlayer(plr)
			arrows.full.ImageTransparency = 0
			arrows.full.Visible = mapOpen
		else
			arrows.mini.Visible = false
			arrows.full.Visible = false
		end
	end
end

local function isObjective(inst: Instance): boolean
	if inst:GetAttribute("ShowOnMinimap") == true then
		return true
	end
	for _, tag in ipairs(SETTINGS.ObjectiveTags) do
		if CollectionService:HasTag(inst, tag) then
			return true
		end
	end
	return false
end

local function getObjectiveColor(inst: Instance): Color3
	local attr = inst:GetAttribute("MinimapColor")
	if typeof(attr) == "Color3" then
		return attr
	end
	return Color3.fromRGB(255, 210, 75)
end

local function addObjective(inst: Instance)
	if objectiveBlips[inst] or not SETTINGS.ShowObjectiveBlips or not isObjective(inst) then
		return
	end
	if not getWorldPosition(inst) then
		return
	end

	objectiveBlips[inst] = {
		mini = createBlip(objectiveFolderMini, getObjectiveColor(inst), 8, inst.Name .. "Blip"),
		full = createBlip(objectiveFolderFull, getObjectiveColor(inst), 10, inst.Name .. "Blip"),
	}
end

local function removeObjective(inst: Instance)
	local blips = objectiveBlips[inst]
	if not blips then
		return
	end
	blips.mini:Destroy()
	blips.full:Destroy()
	objectiveBlips[inst] = nil
end

local function updateObjectives()
	for inst, blips in pairs(objectiveBlips) do
		local pos = getWorldPosition(inst)
		if not inst.Parent or not pos then
			removeObjective(inst)
		else
			blips.mini.Position = worldToMini(pos)
			blips.full.Position = worldToFull(pos)
			blips.mini.Visible = not mapOpen and not potatoMode
			blips.full.Visible = mapOpen and not potatoMode
		end
	end
end

local function scanObjectives(container: Instance?)
	if not container then
		return
	end
	for _, inst in ipairs(container:GetDescendants()) do
		addObjective(inst)
	end
end

local function watchObjectiveContainer(container: Instance?)
	if not container then
		return
	end
	scanObjectives(container)
	addConnection(container.DescendantAdded:Connect(addObjective))
	addConnection(container.DescendantRemoving:Connect(removeObjective))
end

local function watchObjectiveTag(tagName: string)
	for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
		addObjective(inst)
	end
	addConnection(CollectionService:GetInstanceAddedSignal(tagName):Connect(addObjective))
	addConnection(CollectionService:GetInstanceRemovedSignal(tagName):Connect(removeObjective))
end

local function setMapOpen(open: boolean)
	mapOpen = open
	fullFrame.Visible = mapOpen
	miniFrame.Visible = not mapOpen
	localArrow.Visible = not mapOpen and rootPart ~= nil and not (humanoid and humanoid.Health <= 0)
	deathImage.Visible = not mapOpen and humanoid ~= nil and humanoid.Health <= 0
end

local function setZoom(newZoom: number)
	zoom = math.clamp(newZoom, SETTINGS.MinZoom, SETTINGS.MaxZoom)
end

addConnection(miniFrame.MouseEnter:Connect(function()
	hoveringMini = true
end))
addConnection(miniFrame.MouseLeave:Connect(function()
	hoveringMini = false
end))
addConnection(fullFrame.MouseEnter:Connect(function()
	hoveringFull = true
end))
addConnection(fullFrame.MouseLeave:Connect(function()
	hoveringFull = false
end))

addConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end

	if input.KeyCode == Enum.KeyCode.M then
		setMapOpen(not mapOpen)
	elseif input.KeyCode == Enum.KeyCode.P then
		potatoMode = not potatoMode
	elseif input.KeyCode == Enum.KeyCode.Equals or input.KeyCode == Enum.KeyCode.KeypadPlus then
		setZoom(zoom + 0.15)
	elseif input.KeyCode == Enum.KeyCode.Minus or input.KeyCode == Enum.KeyCode.KeypadMinus then
		setZoom(zoom - 0.15)
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		if mapOpen and hoveringFull then
			trySendPing(true)
		elseif hoveringMini then
			trySendPing(false)
		end
	end
end))

addConnection(UserInputService.InputChanged:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseWheel and (hoveringMini or hoveringFull) then
		setZoom(zoom + input.Position.Z * 0.1)
	end
end))

addConnection(placeMarkersRemote.OnClientEvent:Connect(function(fromPlayer, worldPosition, markerKind)
	if typeof(worldPosition) == "Vector3" and typeof(fromPlayer) == "Instance" and fromPlayer:IsA("Player") then
		showPing(fromPlayer, worldPosition)
	end
end))

for _, plr in ipairs(Players:GetPlayers()) do
	createArrowForPlayer(plr)
end
addConnection(Players.PlayerAdded:Connect(createArrowForPlayer))
addConnection(Players.PlayerRemoving:Connect(removeArrowForPlayer))

local function watchMapCenterSource(container: Instance?)
	if not container then
		return
	end

	addConnection(container.ChildAdded:Connect(function()
		refreshMapCenter()
	end))
	addConnection(container.ChildRemoved:Connect(function()
		refreshMapCenter()
	end))
end

local function watchMapContent(container: Instance?)
	watchFolder(container)
	watchObjectiveContainer(container)
	watchMapCenterSource(container)
end

local viewerFolder = Workspace:FindFirstChild("ViewerFolder")
local viewerFolder2 = ReplicatedStorage:FindFirstChild("ViewerFolder2")
local activeMap = Workspace:FindFirstChild("ActiveMap")
local activeMinimap = ReplicatedStorage:FindFirstChild("ActiveMinimap")

watchFolder(viewerFolder)
watchFolder(viewerFolder2)
watchMapContent(activeMap)
watchMapContent(activeMinimap)
refreshMapCenter()

addConnection(Workspace.ChildAdded:Connect(function(child)
	if child.Name == "ActiveMap" then
		watchMapContent(child)
		refreshMapCenter()
	end
end))

addConnection(ReplicatedStorage.ChildAdded:Connect(function(child)
	if child.Name == "ActiveMinimap" then
		watchMapContent(child)
		refreshMapCenter()
	end
end))

for _, tagName in ipairs(SETTINGS.ObjectiveTags) do
	watchObjectiveTag(tagName)
end

if LOCAL_PLAYER.Character then
	bindCharacter(LOCAL_PLAYER.Character)
end
addConnection(LOCAL_PLAYER.CharacterAdded:Connect(bindCharacter))

RunService.RenderStepped:Connect(function()
	local root = rootPart
	if not root then
		return
	end

	localArrow.Rotation = -root.Orientation.Y - 90
	local camera = Workspace.CurrentCamera
	if camera then
		local camYaw = math.deg(math.atan2(-camera.CFrame.LookVector.X, -camera.CFrame.LookVector.Z)) % 360
		directionFrame.Rotation = (-camYaw) % 360
	end

	miniCamera.CFrame = CFrame.new(root.Position + Vector3.new(0, 600 / zoom, 0), root.Position)
	fullCamera.CFrame = CFrame.new(SETTINGS.MapCenter + Vector3.new(0, 6000 / zoom, 0), SETTINGS.MapCenter)

	updatePlayerArrows()
	updateObjectives()
	updatePings()
end)

RunService.Heartbeat:Connect(function(dt)
	cloneAccumulator += dt
	if cloneAccumulator < 1 / SETTINGS.UpdateRate then
		return
	end
	local elapsed = cloneAccumulator
	cloneAccumulator = 0

	mapCenterAccumulator += elapsed
	if mapCenterAccumulator >= SETTINGS.MapCenterRefreshRate then
		mapCenterAccumulator = 0
		refreshMapCenter()
	end

	if not potatoMode then
		updateTrackedClones()
	end
end)

setMapOpen(false)

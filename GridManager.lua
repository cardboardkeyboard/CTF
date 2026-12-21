---- GridManager (Optimized & Adaptive Version)
--local GridManager = {}

---- Libraries
--local ReplicatedStorage = game:GetService("ReplicatedStorage")
--local Workspace = game:GetService("Workspace")

---- Configuration
--local NODE_SIZE = 8 
--local AGENT_HEIGHT = 6 
--local DEBUG_MODE = true

---- MANUAL TUNING
---- Increase this number to move the grid DOWN. Decrease to move it UP.
--local CALIBRATION_OFFSET = 30

---- Grid State
--GridManager.Grid = {}
--GridManager.GridWidth = 0
--GridManager.GridHeight = 0
--GridManager.Origin = Vector3.new(0,0,0)

---- =================================================================================
---- CORE SCANNING LOGIC
---- =================================================================================

--local function checkNodeWalkable(pos, params)
--	-- Ray starts 5 studs above 'pos' and shoots 20 studs down
--	local floorRay = Workspace:Raycast(pos + Vector3.new(0, 5, 0), Vector3.new(0, -20, 0), params)

--	if not floorRay then return false, pos end

--	-- Check for head clearance
--	local headRoom = Workspace:Raycast(floorRay.Position + Vector3.new(0, 0.1, 0), Vector3.new(0, AGENT_HEIGHT, 0), params)
--	if headRoom then return false, floorRay.Position end

--	-- Side clearance
--	local wallCheck = Workspace:Spherecast(floorRay.Position + Vector3.new(0, 2, 0), NODE_SIZE/2.1, Vector3.new(0, 0.1, 0), params)
--	if wallCheck then return false, floorRay.Position end

--	return true, floorRay.Position
--end

--function GridManager.Init(mapInstance)
--	GridManager.Grid = {}

--	if DEBUG_MODE then
--		print("Debug mode enabled. Creating debug folder...")
--		local oldDebug = Workspace:FindFirstChild("GridDebug")
--		if oldDebug then oldDebug:Destroy() end
--		local debugFolder = Instance.new("Folder", Workspace)
--		debugFolder.Name = "GridDebug"
--	end

--	local center, size
--	if mapInstance and mapInstance:IsA("Model") then
--		center, size = mapInstance:GetBoundingBox()
--	else
--		center, size = CFrame.new(0, 5, 0), Vector3.new(200, 0, 200)
--	end

--	-- DYNAMIC HEIGHT CALIBRATION
--	local flagsFolder = mapInstance:FindFirstChild("CaptureArea") and mapInstance.CaptureArea:FindFirstChild("Flags")
--	local referenceFlag = flagsFolder and (flagsFolder:FindFirstChild("Blue Flag") or flagsFolder:FindFirstChild("Red Flag"))

--	local floorHeight = referenceFlag and (referenceFlag.Position.Y - CALIBRATION_OFFSET) or (center.Position.Y - CALIBRATION_OFFSET)

--	GridManager.Origin = Vector3.new(center.Position.X - (size.X / 2), floorHeight, center.Position.Z - (size.Z / 2))
--	GridManager.GridWidth = math.max(1, math.floor(size.X / NODE_SIZE))
--	GridManager.GridHeight = math.max(1, math.floor(size.Z / NODE_SIZE))

--	local rayParams = RaycastParams.new()
--	rayParams.FilterType = Enum.RaycastFilterType.Exclude
--	local ignoreList = {Workspace:FindFirstChild("Players"), Workspace:FindFirstChild("Bots"), Workspace:FindFirstChild("GridDebug")}

--	local captureArea = mapInstance:FindFirstChild("CaptureArea")
--	if captureArea then table.insert(ignoreList, captureArea) end
--	rayParams.FilterDescendantsInstances = ignoreList

--	print("Initializing Grid for " .. mapInstance.Name .. " at Y: " .. floorHeight)

--	-- DIAGNOSTIC COUNTERS
--	local walkableCount = 0
--	local totalCount = 0

--	for x = 1, GridManager.GridWidth do
--		GridManager.Grid[x] = {}
--		for z = 1, GridManager.GridHeight do
--			totalCount += 1
--			local scanPos = GridManager.Origin + Vector3.new(x * NODE_SIZE, 0, z * NODE_SIZE)
--			local isWalkable, actualFloorPos = checkNodeWalkable(scanPos, rayParams)

--			if isWalkable then walkableCount += 1 end

--			if DEBUG_MODE then
--				local p = Instance.new("Part")
--				p.Name = "Node_"..x.."_"..z
--				p.Size = Vector3.new(NODE_SIZE - 0.5, 0.1, NODE_SIZE - 0.5)
--				p.Position = actualFloorPos 
--				p.Anchored = true
--				p.CanCollide = false
--				p.CanQuery = false
--				p.Transparency = 0.7
--				p.Color = isWalkable and Color3.fromRGB(0, 255, 0) or Color3.fromRGB(255, 0, 0)
--				p.Parent = Workspace.GridDebug
--			end

--			GridManager.Grid[x][z] = {
--				Position = actualFloorPos, 
--				Walkable = isWalkable,
--				G = 0, H = 0, F = 0,
--				Parent = nil
--			}
--		end
--		if x % 50 == 0 then task.wait() end
--	end

--	print("--- GRID DIAGNOSTICS ---")
--	print("Total Nodes Scanned: " .. totalCount)
--	print("Walkable Nodes Found: " .. walkableCount)
--	if walkableCount == 0 then
--		warn("CRITICAL: Zero walkable nodes! Check CALIBRATION_OFFSET.")
--	end
--	print("------------------------")
--end

---- =================================================================================
---- NAVIGATION TOOLS (The "GPS" for the Coordinator)
---- =================================================================================

--function GridManager.GetNodeFromWorld(worldPos)
--	if not GridManager.Grid or GridManager.GridWidth == 0 then return nil end
--	local relativePos = worldPos - GridManager.Origin
--	local x = math.clamp(math.floor(relativePos.X / NODE_SIZE), 1, GridManager.GridWidth)
--	local z = math.clamp(math.floor(relativePos.Z / NODE_SIZE), 1, GridManager.GridHeight)
--	return GridManager.Grid[x] and GridManager.Grid[x][z] or nil
--end

--function GridManager.FindPath(startPos, targetPos)
--	local startNode = GridManager.GetNodeFromWorld(startPos)
--	local targetNode = GridManager.GetNodeFromWorld(targetPos)

--	if not startNode or not targetNode or not targetNode.Walkable then
--		return nil
--	end

--	local openSet = {startNode}
--	local closedSet = {}

--	-- Reset nodes for new search
--	for x = 1, GridManager.GridWidth do
--		for z = 1, GridManager.GridHeight do
--			local node = GridManager.Grid[x][z]
--			node.G, node.H, node.F, node.Parent = 0, 0, 0, nil
--		end
--	end

--	while #openSet > 0 do
--		local currentIndex = 1
--		for i = 2, #openSet do
--			if openSet[i].F < openSet[currentIndex].F then currentIndex = i end
--		end

--		local currentNode = table.remove(openSet, currentIndex)
--		table.insert(closedSet, currentNode)

--		if currentNode == targetNode then
--			local path = {}
--			local curr = currentNode
--			while curr ~= nil do
--				table.insert(path, 1, curr)
--				curr = curr.Parent
--			end
--			return path
--		end

--		-- Check Neighbors
--		local rel = currentNode.Position - GridManager.Origin
--		local curX = math.clamp(math.floor(rel.X / NODE_SIZE), 1, GridManager.GridWidth)
--		local curZ = math.clamp(math.floor(rel.Z / NODE_SIZE), 1, GridManager.GridHeight)

--		local neighbors = {
--			{x = curX + 1, z = curZ}, {x = curX - 1, z = curZ},
--			{x = curX, z = curZ + 1}, {x = curX, z = curZ - 1}
--		}

--		for _, nPos in ipairs(neighbors) do
--			local neighbor = GridManager.Grid[nPos.x] and GridManager.Grid[nPos.x][nPos.z]
--			if neighbor and neighbor.Walkable and not table.find(closedSet, neighbor) then
--				local newG = currentNode.G + (currentNode.Position - neighbor.Position).Magnitude
--				local inOpenSet = table.find(openSet, neighbor)
--				if not inOpenSet or newG < neighbor.G then
--					neighbor.G = newG
--					neighbor.H = (neighbor.Position - targetPos).Magnitude
--					neighbor.F = neighbor.G + neighbor.H
--					neighbor.Parent = currentNode
--					if not inOpenSet then table.insert(openSet, neighbor) end
--				end
--			end
--		end
--	end
--	return nil
--end

--return GridManager


local GridManager = {}

-- Services
local Workspace = game:GetService("Workspace")

-- Config (overridden per-map in Init)
local NODE_SIZE = 8  -- default; CTF maps use 3
local AGENT_HEIGHT = 6 
local DEBUG_MODE = true

---- Increase this number to move the grid DOWN. Decrease to move it UP.
--30
local CALIBRATION_OFFSET = 0

-- Grid State
GridManager.Grid = {}
GridManager.GridWidth = 0
GridManager.GridHeight = 0
GridManager.Origin = Vector3.new(0,0,0)

-- =================================================================================
-- INTERNAL: WALKABILITY CHECK
-- =================================================================================

--local function checkNodeWalkable(pos, params)
--	local floorRay = Workspace:Raycast(pos + Vector3.new(0, 5, 0), Vector3.new(0, -20, 0), params)
--	if not floorRay then return false, pos end

--	local headRoom = Workspace:Raycast(floorRay.Position, Vector3.new(0, AGENT_HEIGHT, 0), params)
--	if headRoom then return false, floorRay.Position end
----NODE_SIZE/2.1
--	--local wallCheck = Workspace:Spherecast(floorRay.Position + Vector3.new(0, 2, 0), NODE_SIZE/2.1, Vector3.new(0, 0.1, 0), params)
--	--if wallCheck then return false, floorRay.Position end
	
--	local wallCheck = Workspace:Spherecast(floorRay.Position + Vector3.new(0, 2, 0), NODE_SIZE/2.1, Vector3.new(0, .1, 0), params)
--	if wallCheck then return false, floorRay.Position end


--	return true, floorRay.Position
--end

local function checkNodeWalkable(pos, params)
	-- 1. Floor check: shoot ray down from above
	local floorRay = Workspace:Raycast(pos + Vector3.new(0, 5, 0), Vector3.new(0, -20, 0), params)
	if not floorRay then return false, pos end

	-- 2. Headroom check: ensure bot can stand upright
	local headRoom = Workspace:Raycast(floorRay.Position + Vector3.new(0, 0.1, 0), Vector3.new(0, AGENT_HEIGHT, 0), params)
	if headRoom then return false, floorRay.Position end

	-- 3. Wall check: cast horizontally in all 4 directions at waist height
	local waistPos = floorRay.Position + Vector3.new(0, 2, 0)
	for _, dir in ipairs({
		Vector3.new(NODE_SIZE / 2, 0, 0),
		Vector3.new(-NODE_SIZE / 2, 0, 0),
		Vector3.new(0, 0, NODE_SIZE / 2),
		Vector3.new(0, 0, -NODE_SIZE / 2),
		}) do
		if Workspace:Spherecast(waistPos, 1.5, dir, params) then
			return false, floorRay.Position
		end
	end

	return true, floorRay.Position
end

function GridManager.FindNearestWalkable(worldPos)
    local bestNode = nil
    local bestDist = math.huge
    local centerNode = GridManager.GetNodeFromWorld(worldPos)
    if not centerNode then return nil end
    
    -- search outward in expanding radius
    for radius = 0, 5 do
        for x = -radius, radius do
            for z = -radius, radius do
                local nx = math.clamp(x + math.floor((worldPos - GridManager.Origin).X / NODE_SIZE), 1, GridManager.GridWidth)
                local nz = math.clamp(z + math.floor((worldPos - GridManager.Origin).Z / NODE_SIZE), 1, GridManager.GridHeight)
                local node = GridManager.Grid[nx] and GridManager.Grid[nx][nz]
                if node and node.Walkable then
                    local dist = (node.Position - worldPos).Magnitude
                    if dist < bestDist then
                        bestDist = dist
                        bestNode = node
                    end
                end
            end
        end
        if bestNode then return bestNode end
    end
    return nil
end


local function getY(obj)
	if obj:IsA("Model") then
		local cf = obj:GetBoundingBox()
		return cf.Position.Y
	else
		return obj.Position.Y
	end
end

-- =================================================================================
-- GRID GENERATION
-- =================================================================================

function GridManager.Init(mapInstance)
	GridManager.Grid = {}

	local center, size
	if mapInstance and mapInstance:IsA("Model") then
		center, size = mapInstance:GetBoundingBox()
	else
		center, size = CFrame.new(0, 5, 0), Vector3.new(200, 0, 200)
	end

	local flagsFolder = mapInstance:FindFirstChild("CaptureArea") and mapInstance.CaptureArea:FindFirstChild("Flags")
	local referenceFlag = flagsFolder and (flagsFolder:FindFirstChild("blue flag").base or flagsFolder:FindFirstChild("red flag").base)
	
	local floorHeight = referenceFlag and (getY(referenceFlag) - CALIBRATION_OFFSET)
		or (center.Position.Y - CALIBRATION_OFFSET)

	GridManager.Origin = Vector3.new(
		center.Position.X - (size.X / 2),
		floorHeight,
		center.Position.Z - (size.Z / 2)
	)

	GridManager.GridWidth = math.max(1, math.floor(size.X / NODE_SIZE))
	GridManager.GridHeight = math.max(1, math.floor(size.Z / NODE_SIZE))

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local ignoreList = {
		Workspace:FindFirstChild("Players"),
		Workspace:FindFirstChild("Bots"),
		Workspace:FindFirstChild("GridDebug")
	}

	local captureArea = mapInstance:FindFirstChild("CaptureArea")
	if captureArea then table.insert(ignoreList, captureArea) end

	rayParams.FilterDescendantsInstances = ignoreList

	print("Initializing Grid for", mapInstance.Name)

	local walkableCount = 0
	local totalCount = 0

	for x = 1, GridManager.GridWidth do
		GridManager.Grid[x] = {}

		for z = 1, GridManager.GridHeight do
			totalCount += 1

			local scanPos = GridManager.Origin + Vector3.new(x * NODE_SIZE, 0, z * NODE_SIZE)
			local isWalkable, actualFloorPos = checkNodeWalkable(scanPos, rayParams)

			if isWalkable then walkableCount += 1 end

			GridManager.Grid[x][z] = {
				Position = actualFloorPos,
				Walkable = isWalkable,
				G = 0, H = 0, F = 0,
				Parent = nil
			}
		end

		if x % 50 == 0 then task.wait() end
	end

	print("Nodes:", totalCount, "| Walkable:", walkableCount)
end

-- =================================================================================
-- DEBUG VISUALIZATION
-- =================================================================================

function GridManager.DrawDebug()
	if not GridManager.Grid or GridManager.GridWidth == 0 then
		warn("Grid not initialized!")
		return
	end

	local debugFolder = Workspace:FindFirstChild("GridDebug")

	if not debugFolder then
		debugFolder = Instance.new("Folder")
		debugFolder.Name = "GridDebug"
		debugFolder.Parent = Workspace
	end

	debugFolder:ClearAllChildren()

	for x = 1, GridManager.GridWidth do
		for z = 1, GridManager.GridHeight do
			local node = GridManager.Grid[x][z]

			local p = Instance.new("Part")
			p.Size = Vector3.new(NODE_SIZE - 0.5, 0.1, NODE_SIZE - 0.5)
			p.Position = node.Position
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.Transparency = 0.7
			p.Color = node.Walkable and Color3.fromRGB(0,255,0) or Color3.fromRGB(255,0,0)
			p.Parent = debugFolder
		end
	end

	print("Debug grid drawn")
end

function GridManager.ClearDebug()
	local debugFolder = Workspace:FindFirstChild("GridDebug")
	if debugFolder then
		debugFolder:Destroy()
		print("Debug grid cleared")
	end
end

function GridManager.ToggleDebug()
	local debugFolder = Workspace:FindFirstChild("GridDebug")

	if debugFolder then
		GridManager.ClearDebug()
	else
		GridManager.DrawDebug()
	end
end

-- =================================================================================
-- STUDIO HELPER (KEY FEATURE)
-- =================================================================================

function GridManager.InitForStudio(mapInstance)
	GridManager.Init(mapInstance)
	GridManager.DrawDebug()
end

-- =================================================================================
-- NAVIGATION (UNCHANGED)
-- =================================================================================

function GridManager.GetNodeFromWorld(worldPos)
	if not GridManager.Grid or GridManager.GridWidth == 0 then return nil end

	local relativePos = worldPos - GridManager.Origin
	local x = math.clamp(math.floor(relativePos.X / NODE_SIZE), 1, GridManager.GridWidth)
	local z = math.clamp(math.floor(relativePos.Z / NODE_SIZE), 1, GridManager.GridHeight)

	return GridManager.Grid[x] and GridManager.Grid[x][z] or nil
end

function GridManager.FindPath(startPos, targetPos)
	--local startNode = GridManager.GetNodeFromWorld(startPos)
	--local targetNode = GridManager.GetNodeFromWorld(targetPos)

	--if not startNode or not targetNode or not targetNode.Walkable then
	--	return nil
	--end

	local startNode = GridManager.GetNodeFromWorld(startPos)
	local targetNode = GridManager.GetNodeFromWorld(targetPos)

	-- if start is non-walkable (e.g. bot spawned inside a wall), find the nearest open node
	if not startNode or not startNode.Walkable then
		startNode = GridManager.FindNearestWalkable(startPos)
		if not startNode then return nil end
	end

	if not targetNode or not targetNode.Walkable then
		targetNode = GridManager.FindNearestWalkable(targetPos)
		if not targetNode then return nil end
	end

	local openSet = {startNode}
	local closedSet = {}
	for x = 1, GridManager.GridWidth do
		for z = 1, GridManager.GridHeight do
			local node = GridManager.Grid[x][z]
			node.G, node.H, node.F, node.Parent = 0, 0, 0, nil
		end
	end

	while #openSet > 0 do
		local currentIndex = 1
		for i = 2, #openSet do
			if openSet[i].F < openSet[currentIndex].F then
				currentIndex = i
			end
		end

		local currentNode = table.remove(openSet, currentIndex)
		table.insert(closedSet, currentNode)

		if currentNode == targetNode then
			local path = {}
			local curr = currentNode

			while curr do
				table.insert(path, 1, curr)
				curr = curr.Parent
			end

			return path
		end

		local rel = currentNode.Position - GridManager.Origin
		local curX = math.floor(rel.X / NODE_SIZE)
		local curZ = math.floor(rel.Z / NODE_SIZE)

		local neighbors = {
			{x = curX + 1, z = curZ},
			{x = curX - 1, z = curZ},
			{x = curX, z = curZ + 1},
			{x = curX, z = curZ - 1}
		}

		for _, nPos in ipairs(neighbors) do
			local neighbor = GridManager.Grid[nPos.x] and GridManager.Grid[nPos.x][nPos.z]

			if neighbor and neighbor.Walkable and not table.find(closedSet, neighbor) then
				local newG = currentNode.G + (currentNode.Position - neighbor.Position).Magnitude
				local inOpen = table.find(openSet, neighbor)

				if not inOpen or newG < neighbor.G then
					neighbor.G = newG
					neighbor.H = (neighbor.Position - targetPos).Magnitude
					neighbor.F = neighbor.G + neighbor.H
					neighbor.Parent = currentNode

					if not inOpen then
						table.insert(openSet, neighbor)
					end
				end
			end
		end
	end

	return nil
end

-- =================================================================================
-- FACTORY: creates an independent grid instance for one match
-- =================================================================================

function GridManager.new(mapInstance)
	local AGENT_HEIGHT = 6
	local CALIBRATION_OFFSET = 0
	local NODE_SIZE = (mapInstance and mapInstance:FindFirstChild("Castle")) and 3 or 8

	local Grid = {}
	local GridWidth = 0
	local GridHeight = 0
	local Origin = Vector3.new(0, 0, 0)

	local function checkWalkable(pos, params)
		local floorRay = Workspace:Raycast(pos + Vector3.new(0, 5, 0), Vector3.new(0, -20, 0), params)
		if not floorRay then return false, pos end

		local headRoom = Workspace:Raycast(floorRay.Position + Vector3.new(0, 0.1, 0), Vector3.new(0, AGENT_HEIGHT, 0), params)
		if headRoom then return false, floorRay.Position end

		local waistPos = floorRay.Position + Vector3.new(0, 2, 0)
		for _, dir in ipairs({
			Vector3.new(NODE_SIZE / 2, 0, 0), Vector3.new(-NODE_SIZE / 2, 0, 0),
			Vector3.new(0, 0, NODE_SIZE / 2), Vector3.new(0, 0, -NODE_SIZE / 2),
		}) do
			if Workspace:Spherecast(waistPos, 1.5, dir, params) then
				return false, floorRay.Position
			end
		end
		return true, floorRay.Position
	end

	local inst = {}

	function inst.GetNodeFromWorld(worldPos)
		if not Grid or GridWidth == 0 then return nil end
		local rel = worldPos - Origin
		local x = math.clamp(math.floor(rel.X / NODE_SIZE), 1, GridWidth)
		local z = math.clamp(math.floor(rel.Z / NODE_SIZE), 1, GridHeight)
		return Grid[x] and Grid[x][z] or nil
	end

	function inst.FindNearestWalkable(worldPos)
		local bestNode, bestDist = nil, math.huge
		local centerNode = inst.GetNodeFromWorld(worldPos)
		if not centerNode then return nil end
		for radius = 0, 5 do
			for x = -radius, radius do
				for z = -radius, radius do
					local nx = math.clamp(x + math.floor((worldPos - Origin).X / NODE_SIZE), 1, GridWidth)
					local nz = math.clamp(z + math.floor((worldPos - Origin).Z / NODE_SIZE), 1, GridHeight)
					local node = Grid[nx] and Grid[nx][nz]
					if node and node.Walkable then
						local dist = (node.Position - worldPos).Magnitude
						if dist < bestDist then bestDist = dist; bestNode = node end
					end
				end
			end
			if bestNode then return bestNode end
		end
		return nil
	end

	function inst.FindPath(startPos, targetPos)
		local startNode = inst.GetNodeFromWorld(startPos)
		local targetNode = inst.GetNodeFromWorld(targetPos)

		if not startNode or not startNode.Walkable then
			startNode = inst.FindNearestWalkable(startPos)
			if not startNode then return nil end
		end
		if not targetNode or not targetNode.Walkable then
			targetNode = inst.FindNearestWalkable(targetPos)
			if not targetNode then return nil end
		end

		local openSet = {startNode}
		local closedSet = {}
		for x = 1, GridWidth do
			for z = 1, GridHeight do
				local n = Grid[x][z]
				n.G, n.H, n.F, n.Parent = 0, 0, 0, nil
			end
		end

		while #openSet > 0 do
			local idx = 1
			for i = 2, #openSet do
				if openSet[i].F < openSet[idx].F then idx = i end
			end
			local current = table.remove(openSet, idx)
			table.insert(closedSet, current)

			if current == targetNode then
				local path, curr = {}, current
				while curr do table.insert(path, 1, curr); curr = curr.Parent end
				return path
			end

			local rel = current.Position - Origin
			local curX = math.floor(rel.X / NODE_SIZE)
			local curZ = math.floor(rel.Z / NODE_SIZE)
			for _, nPos in ipairs({
				{x=curX+1,z=curZ},{x=curX-1,z=curZ},{x=curX,z=curZ+1},{x=curX,z=curZ-1}
			}) do
				local neighbor = Grid[nPos.x] and Grid[nPos.x][nPos.z]
				if neighbor and neighbor.Walkable and not table.find(closedSet, neighbor) then
					local newG = current.G + (current.Position - neighbor.Position).Magnitude
					local inOpen = table.find(openSet, neighbor)
					if not inOpen or newG < neighbor.G then
						neighbor.G = newG
						neighbor.H = (neighbor.Position - targetPos).Magnitude
						neighbor.F = neighbor.G + neighbor.H
						neighbor.Parent = current
						if not inOpen then table.insert(openSet, neighbor) end
					end
				end
			end
		end
		return nil
	end

	-- initialise grid from map
	local center, size
	if mapInstance and mapInstance:IsA("Model") then
		center, size = mapInstance:GetBoundingBox()
	else
		center, size = CFrame.new(0, 5, 0), Vector3.new(200, 0, 200)
	end

	local flagsFolder = mapInstance and mapInstance:FindFirstChild("CaptureArea")
		and mapInstance.CaptureArea:FindFirstChild("Flags")
	local refFlag = flagsFolder
		and (flagsFolder:FindFirstChild("blue flag") and flagsFolder:FindFirstChild("blue flag"):FindFirstChild("base")
		or   flagsFolder:FindFirstChild("red flag")  and flagsFolder:FindFirstChild("red flag"):FindFirstChild("base"))

	local floorHeight
	if refFlag then
		floorHeight = (refFlag:IsA("Model") and refFlag:GetBoundingBox().Position.Y or refFlag.Position.Y) - CALIBRATION_OFFSET
	else
		floorHeight = center.Position.Y - CALIBRATION_OFFSET
	end

	Origin = Vector3.new(center.Position.X - size.X / 2, floorHeight, center.Position.Z - size.Z / 2)
	GridWidth  = math.max(1, math.floor(size.X / NODE_SIZE))
	GridHeight = math.max(1, math.floor(size.Z / NODE_SIZE))

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignoreList = {
		Workspace:FindFirstChild("Players"),
		Workspace:FindFirstChild("Bots"),
		Workspace:FindFirstChild("GridDebug"),
	}
	local captureArea = mapInstance and mapInstance:FindFirstChild("CaptureArea")
	if captureArea then table.insert(ignoreList, captureArea) end
	rayParams.FilterDescendantsInstances = ignoreList

	local walkable, total = 0, 0
	for x = 1, GridWidth do
		Grid[x] = {}
		for z = 1, GridHeight do
			total += 1
			local scanPos = Origin + Vector3.new(x * NODE_SIZE, 0, z * NODE_SIZE)
			local isWalkable, floorPos = checkWalkable(scanPos, rayParams)
			if isWalkable then walkable += 1 end
			Grid[x][z] = { Position = floorPos, Walkable = isWalkable, G=0, H=0, F=0, Parent=nil }
		end
		if x % 50 == 0 then task.wait() end
	end
	print("GridManager.new:", mapInstance and mapInstance.Name, "| NODE_SIZE:", NODE_SIZE, "| Walkable:", walkable, "/", total)

	return inst
end

return GridManager
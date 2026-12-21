local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingCoordinator = {}

-- Load the floor-specific pathfinding managers
local GridManager = require(ReplicatedStorage.GridManager)

-- =================================================================================
-- CONFIGURATION: Portals
-- =================================================================================
PathfindingCoordinator.Portals = {
	["F1_StairsA_Bottom"] = {
		Name = "F1_StairsA_Bottom",
		Floor = 1,
		WorldPos = Vector3.new(-580, 13, 10),
		Manager = GridManager,
		ConnectedTo = "F2_StairsA_Top",
		Connections = {}
	},
	["F2_StairsA_Top"] = {
		Name = "F2_StairsA_Top",
		Floor = 2,
		WorldPos = Vector3.new(-580, 45, 10),
		Manager = GridManager,
		ConnectedTo = "F1_StairsA_Bottom",
		Connections = {}
	},
}

local PATH_CHANGE_FLOOR_COST = 100

local function GetFloorManager(worldPos)
	-- Currently forced to Floor 1
	return 1, GridManager
end

-- =================================================================================
-- HIGH-LEVEL A* HELPERS
-- =================================================================================
local function GetHighLevelHeuristic(currentFloor, targetFloor)
	return (currentFloor ~= targetFloor and PATH_CHANGE_FLOOR_COST) or 0
end

local function CalculatePortalCost(portalA, portalB)
	if portalA.ConnectedTo == portalB.Name and portalB.ConnectedTo == portalA.Name then
		return PATH_CHANGE_FLOOR_COST
	end

	if portalA.Floor == portalB.Floor then
		local path = portalA.Manager.FindPath(portalA.WorldPos, portalB.WorldPos)
		if path then
			return #path 
		else
			return math.huge
		end
	end
	return math.huge
end

local function HighLevelAStar(startPortalName, targetPortalName)
	local openSet = {} 
	local gCosts = {} 
	local parents = {} 

	local function GetHighLevelNeighbours(portalName)
		local neighbors = {}
		local portal = PathfindingCoordinator.Portals[portalName]
		if portal.ConnectedTo then table.insert(neighbors, portal.ConnectedTo) end
		for _, neighborName in ipairs(portal.Connections) do
			table.insert(neighbors, neighborName)
		end
		return neighbors
	end

	local function InsertInOrder(set, name, g)
		local h = GetHighLevelHeuristic(PathfindingCoordinator.Portals[name].Floor, PathfindingCoordinator.Portals[targetPortalName].Floor)
		local f = g + h
		for i = 1, #set do
			local neighborG = gCosts[set[i]] or math.huge
			local neighborH = GetHighLevelHeuristic(PathfindingCoordinator.Portals[set[i]].Floor, PathfindingCoordinator.Portals[targetPortalName].Floor)
			local neighborF = neighborG + neighborH
			if f < neighborF or (f == neighborF and h < neighborH) then
				table.insert(set, i, name)
				return
			end
		end
		table.insert(set, name)
	end

	gCosts[startPortalName] = 0
	InsertInOrder(openSet, startPortalName, 0)

	while #openSet > 0 do
		local currentPortalName = table.remove(openSet, 1)
		if currentPortalName == targetPortalName then
			local path = {}
			local current = targetPortalName
			while current ~= startPortalName do
				table.insert(path, current)
				current = parents[current]
			end
			table.insert(path, startPortalName)
			local reversedPath = {}
			for i = #path, 1, -1 do table.insert(reversedPath, path[i]) end
			return reversedPath
		end

		local currentPortal = PathfindingCoordinator.Portals[currentPortalName]
		for _, neighborName in ipairs(GetHighLevelNeighbours(currentPortalName)) do
			local neighborPortal = PathfindingCoordinator.Portals[neighborName]
			local costToNeighbor = CalculatePortalCost(currentPortal, neighborPortal)
			local newGCost = gCosts[currentPortalName] + costToNeighbor

			if newGCost < (gCosts[neighborName] or math.huge) then
				gCosts[neighborName] = newGCost
				parents[neighborName] = currentPortalName
				InsertInOrder(openSet, neighborName, newGCost)
			end
		end
	end
	return nil 
end

local function FindClosestPortal(pos, manager)
	local closestPortal = nil
	local minDistance = math.huge
	for name, data in pairs(PathfindingCoordinator.Portals) do
		if data.Manager == manager then
			local dist = (pos - data.WorldPos).Magnitude
			if dist < minDistance then
				minDistance = dist
				closestPortal = name
			end
		end
	end
	return closestPortal
end

-- =================================================================================
-- MAIN ENTRY POINT
-- =================================================================================

function PathfindingCoordinator.FindGlobalPath(startPos, targetPos, gridInstance)

	-- use the provided per-match grid instance; fall back to the legacy singleton
	local grid = gridInstance or GridManager

	local startFloor, startManager = GetFloorManager(startPos)
	local targetFloor, targetManager = GetFloorManager(targetPos)

	if not startManager or not targetManager then
		warn("Coordinator: Start or Target outside boundaries.")
		return nil
	end

	-- Case 1: Same Floor
	if startFloor == targetFloor then
		return grid.FindPath(startPos, targetPos)
	end

	-- Case 2: Multi-Floor
	local startPortalName = FindClosestPortal(startPos, startManager)
	local targetPortalName = FindClosestPortal(targetPos, targetManager)

	local portalSequence = HighLevelAStar(startPortalName, targetPortalName)

	if not portalSequence then
		warn("Coordinator: High-level A* failed.")
		return nil
	end

	local finalPath = {}
	local currentPos = startPos

	-- Segment 1: Start -> First Portal
	local firstPortalData = PathfindingCoordinator.Portals[portalSequence[1]]
	local pathSegment1 = startManager.FindPath(currentPos, firstPortalData.WorldPos)

	if not pathSegment1 then return nil end
	for _, node in ipairs(pathSegment1) do table.insert(finalPath, node) end
	currentPos = firstPortalData.WorldPos

	-- Intermediate Segments
	for i = 1, #portalSequence - 1 do
		local currentPortalName = portalSequence[i]
		local nextPortalName = portalSequence[i+1]
		local currentPortalData = PathfindingCoordinator.Portals[currentPortalName]
		local nextPortalData = PathfindingCoordinator.Portals[nextPortalName]

		if currentPortalData.Floor ~= nextPortalData.Floor then
			table.insert(finalPath, { Position = currentPortalData.WorldPos, isPortal = true, Floor = currentPortalData.Floor })
			currentPos = nextPortalData.WorldPos
		else
			local segment = currentPortalData.Manager.FindPath(currentPos, nextPortalData.WorldPos)
			if not segment then return nil end
			for _, node in ipairs(segment) do table.insert(finalPath, node) end
			currentPos = nextPortalData.WorldPos
		end
	end

	-- Segment Last: Last Portal -> Target
	local pathSegmentLast = targetManager.FindPath(currentPos, targetPos)

	if not pathSegmentLast then return nil end
	for _, node in ipairs(pathSegmentLast) do table.insert(finalPath, node) end

	return finalPath
end

return PathfindingCoordinator
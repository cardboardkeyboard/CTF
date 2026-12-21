-- SERVICES
local TextChatService = game:GetService("TextChatService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local StartFlagDropoffLogicEvent = ReplicatedStorage:WaitForChild("StartFlagDropoffLogicEvent") :: BindableEvent
local MatchManager = require(ReplicatedStorage.MatchManager)

-- REMOTE EVENTS
local FlagPickedUpBindable = ReplicatedStorage:WaitForChild("FlagPickedUpBindable") :: BindableEvent
local unhighlightEntity = ReplicatedStorage:WaitForChild("unhighlightEntity") :: RemoteEvent
local eventRepeatingScoreEventBlue = ReplicatedStorage:WaitForChild("RepeatingScoreEventBlue") :: RemoteEvent
local eventRepeatingScoreEventRed = ReplicatedStorage:WaitForChild("RepeatingScoreEventRed")
local eventScoreMessage = ReplicatedStorage:WaitForChild("ScoreMessageEvent")
local BotDroppedFlagOff = ReplicatedStorage:WaitForChild("BotDroppedFlagOff") :: BindableEvent
local FlagAlertEvent    = ReplicatedStorage:WaitForChild("FlagAlertEvent") :: RemoteEvent

local function fireAlert(matchId, action, carrier, flagTeam)
	if not MatchManager[matchId] then return end
	for _, p in ipairs(MatchManager[matchId].playerData.players) do
		FlagAlertEvent:FireClient(p, action, carrier, flagTeam)
	end
end

-- Fire a RemoteEvent to only the players in a specific match
local function fireToMatchPlayers(matchId, remoteEvent, ...)
	if not MatchManager[matchId] then return end
	for _, p in ipairs(MatchManager[matchId].playerData.players) do
		remoteEvent:FireClient(p, ...)
	end
end

-- Tracks when each flag was picked up (flagModel -> tick())
local flagPickupTimes = {}

-- Tracks the pending auto-score timer per flag (flagModel -> task thread)
-- Cancelled when the flag is returned to base normally or the carrier dies.
local flagTimers = {}

function DestroyFlag(entity, flagTool, flagModel, matchId)

	local flagToolname = flagTool.Name
	
	-- reset flag booleans
	if flagToolname == "redflag" then
		MatchManager[matchId].flagData.IsRedFlagPickedUp = false
		MatchManager[matchId].flagData.walkable.isRedDropOffWalkable = true
	elseif flagToolname == "blueflag" then
		MatchManager[matchId].flagData.IsBlueFlagPickedUp = false
		MatchManager[matchId].flagData.walkable.isBlueDropOffWalkable = true
	end
	
	-- reset flag transparency
	flagModel.base.Transparency = 0
	flagModel.Part.Transparency = 0
	flagModel.base.CanCollide = true
	flagModel.Part.CanCollide = true
	
	print("IsRedDropOffWalkable after: ",MatchManager[matchId].flagData.walkable.isRedDropOffWalkable)
	print("IsRedFlagPickedUp: ", MatchManager[matchId].flagData.IsRedFlagPickedUp)
	-- Destroy Flag in Backpack
	if entity:IsA("Player") and entity.Backpack:FindFirstChild(flagToolname) and entity.Backpack[flagToolname]:IsA("Tool") then
		entity.Backpack[flagToolname]:Destroy()
		
	-- Destroy Flag in Character (tool is equipped), bots don't have a backpack or character
	elseif entity:IsA("Player") and entity.Character and entity.Character:FindFirstChild(flagToolname) and entity.Character[flagToolname]:IsA("Tool") then
		entity.Character[flagToolname]:Destroy()
	elseif entity:IsA("Model") and entity:FindFirstChild(flagToolname) and entity[flagToolname]:IsA("Tool") then
		entity[flagToolname]:Destroy()
	end
	
	-- Cancel the 20-second auto-score timer if it hasn't fired yet
	if flagTimers[flagModel] then
		task.cancel(flagTimers[flagModel])
		flagTimers[flagModel] = nil
	end

	-- remove the flag:entity relationship from the currentFlagHolders Table
	MatchManager[matchId].flagData.currentFlagHolders[flagModel] = nil
	flagPickupTimes[flagModel] = nil
end

-- RETURNS: FLAG TOOL(OBJECT) FROM ENTITY
function getFlagToolFromEntity(entity, flagname)
	
	local Flag = nil
	
	if entity:IsA("Player") and entity.Backpack:FindFirstChild(flagname) and entity.Backpack[flagname]:IsA("Tool") then
		Flag = entity.Backpack[flagname]
	elseif entity:IsA("Player") and entity.Character and entity.Character:FindFirstChild(flagname) and entity.Character[flagname]:IsA("Tool") then
		Flag = entity.Character[flagname]
	else
		Flag = entity:FindFirstChild(flagname)
	end

	return Flag
end

local HOLD_TIME_AUTO_SCORE = 20 -- seconds before auto-scoring 2 points

-- Auto-scores 2 points for a player who held the flag long enough without returning.
-- Called by the 20-second timer; also handles resetting the flag back to the enemy base.
local function autoScoreFlag(entity, flagToolname, flagModel, matchId)
	if not MatchManager[matchId] then return end
	-- Guard: make sure this entity still holds the flag (they may have died just before the timer fired)
	if MatchManager[matchId].flagData.currentFlagHolders[flagModel] ~= entity then return end

	local flagTool = getFlagToolFromEntity(entity, flagToolname)
	if not flagTool then return end

	local flagTeam = (flagToolname == "redflag") and "Red" or "Blue"

	if entity.Team.Name == "Blue" then
		fireToMatchPlayers(matchId, eventRepeatingScoreEventBlue, "Stop")
		MatchManager[matchId].scoreBlue.Value += 2
	elseif entity.Team.Name == "Red" then
		fireToMatchPlayers(matchId, eventRepeatingScoreEventRed, "Stop")
		MatchManager[matchId].scoreRed.Value += 2
	end

	fireAlert(matchId, "FlagScoredBonus", entity, flagTeam)
	DestroyFlag(entity, flagTool, flagModel, matchId)
	clearHighlight(entity, matchId)
end

FlagPickedUpBindable.Event:Connect(function(entity, flagToolname, flagModel, matchId)

	MatchManager[matchId].flagData.currentFlagHolders[flagModel] = entity
	flagPickupTimes[flagModel] = tick()

	-- Start the 20-second hold timer — only for players, not bots
	-- (bots use BotDroppedFlagOff for their scoring)
	if entity:IsA("Player") then
		flagTimers[flagModel] = task.delay(HOLD_TIME_AUTO_SCORE, function()
			flagTimers[flagModel] = nil
			autoScoreFlag(entity, flagToolname, flagModel, matchId)
		end)
	end

	local humanoid = nil
	if entity:IsA("Player") then
		humanoid = entity.Character:WaitForChild("Humanoid")
	else
		humanoid = entity:WaitForChild("Humanoid")
	end

	local function dropFlagOnDeath()
		if not MatchManager[matchId] then return end
		if MatchManager[matchId].flagData.currentFlagHolders[flagModel] ~= entity then return end

		print(entity.Name," died with the flag!")

		local flagTeam = (flagToolname == "redflag") and "Red" or "Blue"
		local stopEvent = (flagToolname == "redflag") and eventRepeatingScoreEventBlue or eventRepeatingScoreEventRed
		fireToMatchPlayers(matchId, stopEvent, "Stop")
		fireAlert(matchId, "FlagDropped", entity, flagTeam)

		local flagTool = getFlagToolFromEntity(entity, flagToolname)
		if flagTool then
			DestroyFlag(entity, flagTool, flagModel, matchId)
		else
			-- Tool already gone (character destroyed before we could destroy it).
			-- Reset the flag model + flagData so the flag respawns on its base.
			if flagToolname == "redflag" then
				MatchManager[matchId].flagData.IsRedFlagPickedUp = false
				MatchManager[matchId].flagData.walkable.isRedDropOffWalkable = true
			elseif flagToolname == "blueflag" then
				MatchManager[matchId].flagData.IsBlueFlagPickedUp = false
				MatchManager[matchId].flagData.walkable.isBlueDropOffWalkable = true
			end
			flagModel.base.Transparency = 0
			flagModel.Part.Transparency = 0
			flagModel.base.CanCollide = true
			flagModel.Part.CanCollide = true
			if flagTimers[flagModel] then
				task.cancel(flagTimers[flagModel])
				flagTimers[flagModel] = nil
			end
			MatchManager[matchId].flagData.currentFlagHolders[flagModel] = nil
			flagPickupTimes[flagModel] = nil
		end
		clearHighlight(entity, matchId)
	end

	-- If the humanoid is already dead at pickup time (pickup event raced with
	-- death), Died:Once would never re-fire — run the cleanup immediately so
	-- the flag doesn't stay stuck in the "held" state.
	if humanoid.Health <= 0 then
		dropFlagOnDeath()
		return
	end

	humanoid.Died:Once(dropFlagOnDeath)
end)


-- since the bot does not actually touch the border, we need to use a bindable event to tell the 
-- server that the bot has dropped off the flag
BotDroppedFlagOff.Event:Connect(function(BOT_MODEL, FlagModel, matchId)
	
	print("Bot has dropped off the flag!")
	
	-- Flag:Entity relationship table
	local FlagHolders = MatchManager[matchId].flagData.currentFlagHolders
	local BotIsFlagHolder = FlagHolders[FlagModel] == BOT_MODEL

	if CollectionService:HasTag(BOT_MODEL, "Blue") and BotIsFlagHolder then
		print("Blue bot captured the flag!")
		fireToMatchPlayers(matchId, eventRepeatingScoreEventBlue, "Stop")
		MatchManager[matchId].scoreBlue.Value += 1
		fireToMatchPlayers(matchId, eventScoreMessage, "The Blue team has captured the flag!")
		local flagTool = getFlagToolFromEntity(BOT_MODEL, "redflag")
		DestroyFlag(BOT_MODEL, flagTool, FlagModel , matchId)
		clearHighlight(BOT_MODEL, matchId)
		
	elseif CollectionService:HasTag(BOT_MODEL, "Red") and BotIsFlagHolder then
		print("Red bot captured the flag!")
		fireToMatchPlayers(matchId, eventRepeatingScoreEventRed, "Stop")
		MatchManager[matchId].scoreRed.Value += 1
		fireToMatchPlayers(matchId, eventScoreMessage, "The Red team has captured the flag!")
		local flagTool = getFlagToolFromEntity(BOT_MODEL, "blueflag")
		DestroyFlag(BOT_MODEL, flagTool, FlagModel , matchId)
		clearHighlight(BOT_MODEL, matchId)
	end
end)

function clearHighlight(entity, matchId)
	print("clearHighlight on Entity...")
	local matchPlayers = MatchManager[matchId].playerData.players
	
	print(matchPlayers)
	
	for _, player in pairs(matchPlayers) do
		unhighlightEntity:FireClient(player, entity) 
	end
end

-- Per-match debounce: matchId -> bool
local matchDebounce = {}

function flagDropOffLogic(player, matchId, flagModel)
	if matchDebounce[matchId] then return end
	matchDebounce[matchId] = true

	-- Base return always scores 1 point.
	-- 2-point bonus is awarded automatically after holding for 20 seconds (see autoScoreFlag).
	local flagTeam = (flagModel.Name == "red flag") and "Red" or "Blue"

	if player.Team.Name == "Blue" then 

		fireToMatchPlayers(matchId, eventRepeatingScoreEventBlue, "Stop")
		MatchManager[matchId].scoreBlue.Value += 1
		task.wait(1)
		
		local flagTool = getFlagToolFromEntity(player, "redflag")
		DestroyFlag(player, flagTool, flagModel, matchId)
		clearHighlight(player, matchId)
		fireAlert(matchId, "FlagScored", player, flagTeam)
		
	elseif player.Team.Name == "Red" then

		fireToMatchPlayers(matchId, eventRepeatingScoreEventRed, "Stop")
		MatchManager[matchId].scoreRed.Value += 1
		task.wait(1)
		
		local flagTool = getFlagToolFromEntity(player, "blueflag")
		DestroyFlag(player, flagTool, flagModel, matchId)
		clearHighlight(player, matchId)
		fireAlert(matchId, "FlagScored", player, flagTeam)
	end
	task.wait(1)
	matchDebounce[matchId] = false
end

StartFlagDropoffLogicEvent.Event:Connect(function(matchId)
	
	print("Starting Flag Dropoff Logic Event....")

	local captureArea = MatchManager[matchId].mapInstance:FindFirstChild("CaptureArea")
	if not captureArea then
		print("No CaptureArea on this map, skipping dropoff setup")
		return
	end
	local endZone = captureArea:FindFirstChild("EndZone")
	if not endZone then
		print("No EndZone in CaptureArea, skipping dropoff setup")
		return
	end

	-- Map uses BlueControlPoint and RedControlPoint models, each with a "Zone" part.
	-- BlueControlPoint = Blue team's home base → Blue team scores here by depositing the Red flag.
	-- RedControlPoint  = Red team's home base  → Red team scores here by depositing the Blue flag.
	local controlPointConfig = {
		BlueControlPoint = {
			flagName    = "red flag",   -- Blue team captures the Red flag
			scoringTeam = "Blue",
			walkableKey = "isRedDropOffWalkable",
		},
		RedControlPoint = {
			flagName    = "blue flag",  -- Red team captures the Blue flag
			scoringTeam = "Red",
			walkableKey = "isBlueDropOffWalkable",
		},
	}

	for _, ControlPoint in ipairs(endZone:GetChildren()) do
		local config = controlPointConfig[ControlPoint.Name]
		if not config then continue end

		local zone = ControlPoint:FindFirstChild("Zone")
		if not zone then
			print("Warning: no Zone part found in", ControlPoint.Name)
			continue
		end

		local flagModel = MatchManager[matchId].mapInstance.CaptureArea.Flags:FindFirstChild(config.flagName)
		if not flagModel then
			print("Warning: flag model '" .. config.flagName .. "' not found for", ControlPoint.Name)
			continue
		end

		print("Connected dropoff zone: " .. ControlPoint.Name .. " → scoring team: " .. config.scoringTeam)

		zone.Touched:Connect(function(hit)
			local characterModel = hit:FindFirstAncestorOfClass("Model")
			local hitPlayer = game.Players:GetPlayerFromCharacter(characterModel)
			if not hitPlayer then return end

			-- Debounce: prevent re-triggering while the score is being processed
			if not MatchManager[matchId].flagData.walkable[config.walkableKey] then return end

			-- Only the correct team can score at this zone
			if hitPlayer.Team.Name ~= config.scoringTeam then return end

			-- Player must be the one holding the flag
			local currentFlagHolder = MatchManager[matchId].flagData.currentFlagHolders[flagModel]
			if currentFlagHolder ~= hitPlayer then return end

			print(hitPlayer.Name .. " scoring at " .. ControlPoint.Name)

			-- Lock zone to prevent repeat triggers until flag is destroyed
			MatchManager[matchId].flagData.walkable[config.walkableKey] = false

			flagDropOffLogic(hitPlayer, matchId, flagModel)
		end)
	end
end)

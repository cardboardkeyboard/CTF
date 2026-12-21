local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")
local Teams = game:GetService("Teams")

local FlagPickedUpBindable = ReplicatedStorage:WaitForChild("FlagPickedUpBindable")
local eventRepeatingScoreEventBlue = ReplicatedStorage:WaitForChild("RepeatingScoreEventBlue") :: RemoteEvent
local highlightEntity = ReplicatedStorage:WaitForChild("highlightEntity") :: RemoteEvent
local FlagAlertEvent  = ReplicatedStorage:WaitForChild("FlagAlertEvent") :: RemoteEvent
local BotPickupFlag = ReplicatedStorage.BotPickupUpFlag :: BindableEvent
local StartFlagPickupLogicEvent = ReplicatedStorage:WaitForChild("StartFlagPickupLogicEvent") :: BindableEvent

local MatchManager = require(ReplicatedStorage.MatchManager)

local function setupFlags(matchId)

	local map = MatchManager[matchId].mapInstance
	
	local Flags = map.CaptureArea.Flags

	for _, flag in ipairs(Flags:GetChildren()) do

		local basePart = flag:FindFirstChild("base") :: Part
		
		basePart.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model") 
			
			local player = game.Players:GetPlayerFromCharacter(character)
			
			if not player then
				print("Could not find player from the hit")
				return
			end

			-- Don't allow a dead/dying character to pick up the flag. The corpse can
			-- fire Touched between Died and respawn; if we let it pick up, the flag
			-- state gets set to "held" but Died:Once won't re-fire on an already-dead
			-- humanoid, so the flag would stay stuck forever.
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if not humanoid or humanoid.Health <= 0 then
				return
			end
			
			-- check to prevent the player from picking up their own flag
			if (player.Team.Name == "Blue" and flag.Name == "blue flag")
				or (player.Team.Name == "Red" and flag.Name == "red flag") then
				print("Player is attempting to pick up their own flag!")
				return
			end
			
			--print(MatchManager[matchId])
			
			-- check to prevent the player from picking up the flag if the team already has it
			if player.Team.Name == "Blue" and MatchManager[matchId].flagData.IsRedFlagPickedUp == true then
				print("Blue team already has the red flag!")
				return
			elseif player.Team.Name == "Red" and MatchManager[matchId].flagData.IsBlueFlagPickedUp == true then
				print("Red team already has the blue flag!")
				return
			end
			
			if player.Team.Name == "Blue" then
				MatchManager[matchId].flagData.IsRedFlagPickedUp = true
			elseif player.Team.Name == "Red" then
				MatchManager[matchId].flagData.IsBlueFlagPickedUp = true
			end
			
			-- "blue flag" -> "blueflag" and "red flag" -> "redflag"
			local FlagToolName = string.gsub(flag.Name, " ", "")
			local FlagTool = ServerStorage:FindFirstChild(FlagToolName)

			-- parent the flag tool to the player's backpack
			local clonedTool = FlagTool:Clone()
			clonedTool.Parent = player.Backpack
			
			-- hide the flag object
			flag.base.Transparency = 1
			flag.Part.Transparency = 1
			flag.base.CanCollide = false
			flag.Part.CanCollide = false
			
			print("Flag has been picked up by", player.Name)

			-- Derive which team's flag was stolen ("Red" or "Blue")
			local flagTeam = (flag.Name == "red flag") and "Red" or "Blue"

			-- Highlight the carrier and alert all match players
			for _, matchPlayer in ipairs(MatchManager[matchId].playerData.players) do
				highlightEntity:FireClient(matchPlayer, player)
				FlagAlertEvent:FireClient(matchPlayer, "FlagTaken", player, flagTeam)
			end
			
			-- Fire event to pick up the flag
			FlagPickedUpBindable:Fire(player, FlagToolName, flag, matchId)
		end)
	end
end

StartFlagPickupLogicEvent.Event:Connect(function(matchId)
	print("Starting Flag Pickup Logic Event....")
	setupFlags(matchId)
end)
	
BotPickupFlag.Event:Connect(function(BOT_MODEL : Model, flag : Model, matchId)

	-- if the bot's team already holds the enemy flag, don't pick up again
	if CollectionService:HasTag(BOT_MODEL, "Blue") and MatchManager[matchId].flagData.IsRedFlagPickedUp == true then
		print("Red flag already taken by Blue team!")
		return
	elseif CollectionService:HasTag(BOT_MODEL, "Red") and MatchManager[matchId].flagData.IsBlueFlagPickedUp == true then
		print("Blue flag already taken by Red team!")
		return
	end

	local FlagTool = nil

	if (CollectionService:HasTag(BOT_MODEL, "Blue") and flag.Name ~= "blue flag") or 
		CollectionService:HasTag(BOT_MODEL, "Red") and flag.Name ~= "red flag" then

		-- "blue flag" -> "blueflag" and "red flag" -> "redflag"
		local FlagToolName = string.gsub(flag.Name, " ", "")
		FlagTool = ServerStorage:FindFirstChild(FlagToolName)
		
		-- parent the flag tool to the bot
		local clonedTool = FlagTool:Clone()
		clonedTool.Parent = BOT_MODEL
		
		-- hide the flag object
		flag.base.Transparency = 1
		flag.Part.Transparency = 1
		flag.base.CanCollide = false
		flag.Part.CanCollide = false
		
		if CollectionService:HasTag(BOT_MODEL, "Blue") then
			MatchManager[matchId].flagData.IsRedFlagPickedUp = true
		elseif CollectionService:HasTag(BOT_MODEL, "Red") then
			MatchManager[matchId].flagData.IsBlueFlagPickedUp = true
		end
		
		for _, player in pairs(MatchManager[matchId].playerData.players) do
			highlightEntity:FireClient(player, BOT_MODEL)
		end
		
		print("Bot picked up the flag")

		-- fire event to flagdropoff to set the flag pickup event 
		FlagPickedUpBindable:Fire(BOT_MODEL, FlagToolName, flag, matchId)
	end
end)
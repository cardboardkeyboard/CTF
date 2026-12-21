local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")


local BotManagerBindableFunction = ReplicatedStorage:WaitForChild("BotManagerBindableFunction") :: BindableFunction
local makeBotDamagableByBot = ReplicatedStorage:WaitForChild("makeBotDamagableByBot") :: BindableEvent

local pathfindingExecutorModule = require(ReplicatedStorage.PathfindingExecutorModule)
local MatchManager = require(ReplicatedStorage.MatchManager)
local GameStatus = require(ReplicatedStorage.GameStatus)

local bot_Model = ReplicatedStorage:FindFirstChild("Bot")

local BotRoles = 
	{
		BLUECAPTURER = 0,
		BLUEDEFENDER = 0,
		BLUEATTACKER = 0,
		BLUEDEFENDER_CAPTURER = 0,
		REDCAPTURER = 0,
		REDDEFENDER = 0,
		REDATTACKER = 0,
		REDDEFENDER_CAPTURER = 0,
	}

local isSpawningBlue = false
local isSpawningRed = false
local capturerRoleLimit = 1
local defenderRoleLimit = 1

function createTeamRoles(matchId)

	for name, value in pairs(BotRoles) do
		if string.find(name, "RED") then
			MatchManager[matchId].BotData.BotRoleCount.red[name] = 0
		elseif string.find(name, "BLUE") then
			MatchManager[matchId].BotData.BotRoleCount.blue[name] = 0
		end
	end
end

--local teamSize = 5 -- TODO: CHANGE TO BE DYANMIC
--get team to choose where the bot spawns from previous bot
--decide if it is based on how many players are currently available
--if there are too many bots then destroy enough until it is back to the correct team size
--add a delay when the bot spawns so they don't spawn instantly

local function onBotDied(bot, blueSpawns, redSpawns, matchId, MatchBotFolder)
	local humanoid = bot:findFirstChild("Humanoid") :: Humanoid

	humanoid.Died:Connect(function()
		
		local status = MatchManager[matchId].status
		
		if MatchManager[matchId] == nil or status == GameStatus.GameOver then
			print("Match is over! Stopping bot spawning.")
			return
		end
		
		local roleStr = string.gsub(bot.Name, "BOT$", "")

		-- Kill accompanying defender if this was a capturer
		if roleStr == "BLUECAPTURER" or roleStr == "REDCAPTURER" then
			local teamBots = MatchManager[matchId].BotData.Bots
			local defenderRole = (roleStr == "BLUECAPTURER") and "BLUEDEFENDER_CAPTURERBOT" or "REDDEFENDER_CAPTURERBOT"

			for _, otherBot in ipairs(teamBots) do
				--other bot equals only the ones from teamBOts that are red or blue
				if CollectionService:HasTag(otherBot, "Blue") and roleStr == "BLUECAPTURER" or CollectionService:HasTag(otherBot, "Red") and roleStr == "REDCAPTURER" then
					if otherBot and otherBot.Parent and otherBot.Name == defenderRole then
						local otherHumanoid = otherBot:FindFirstChild("Humanoid")
						if otherHumanoid and otherHumanoid.Health > 0 then
							otherHumanoid.Health = 0
						end
					end
				end
			end
		end
		
		-- after it finds which team the bot is on it trys to spawn another bot but it does not destroy the previous one? im going to test it
		-- also when you call onDied inside of the spawning does it call it recurvsively or does it just setup the onDied event? nvm it does
		if  CollectionService:HasTag(bot, "Blue") then
			
			print("The", bot.Name ,"has died!")
			bot:Destroy() -- i just added this
			
			local roleStr = string.gsub(bot.Name, "BOT$", "")
			MatchManager[matchId].BotData.BotRoleCount["blue"][roleStr] -= 1
			--blueTeamCount -= 1
			MatchManager[matchId].BotData.blueTeamCount -= 1
			
			while isSpawningBlue do
				task.wait(0.1) -- Check every 0.1 seconds
			end
			isSpawningBlue = true
			-- Spawn exactly one replacement bot for the one that just died
			if MatchManager[matchId].BotData.blueTeamCount + MatchManager[matchId].playerData.blueTeamCount < MatchManager[matchId].teamSize then
				task.wait(1)
				local bot = bot_Model:Clone()
				bot.Parent = MatchBotFolder

				local role = AssignRole("blue",matchId)
				bot.Name = role .. "BOT"
				CollectionService:AddTag(bot, "Blue")
				spawnBot(bot, blueSpawns, role, matchId)
				makeBotDamagableByBot:Fire(bot)
				MatchManager[matchId].BotData.Bots[bot] = bot
				MatchManager[matchId].BotData.blueTeamCount += 1
				onBotDied(bot,blueSpawns,redSpawns,matchId, MatchBotFolder)
			end
			isSpawningBlue = false
		else
			print("The", bot.Name ,"has died!")
			bot:Destroy()
			
			local roleStr = string.gsub(bot.Name, "BOT$", "")
			MatchManager[matchId].BotData.BotRoleCount["red"][roleStr] -= 1
			--redTeamCount -= 1
			MatchManager[matchId].BotData.redTeamCount -= 1

			while isSpawningRed do
				task.wait(0.1) -- Check every 0.1 seconds
			end
			isSpawningRed = true
			-- Spawn exactly one replacement bot for the one that just died
			if MatchManager[matchId].BotData.redTeamCount + MatchManager[matchId].playerData.redTeamCount < MatchManager[matchId].teamSize then
				task.wait(1)
				local bot = bot_Model:Clone()
				bot.Parent = MatchBotFolder

				local role = AssignRole("red",matchId)
				bot.Name = role .. "BOT"
				CollectionService:AddTag(bot, "Red")
				spawnBot(bot, redSpawns, role,matchId)
				makeBotDamagableByBot:Fire(bot)
				MatchManager[matchId].BotData.Bots[bot] = bot
				MatchManager[matchId].BotData.redTeamCount += 1
				onBotDied(bot,blueSpawns,redSpawns,matchId, MatchBotFolder)
			end
			isSpawningRed = false
		end
	end)

end

function spawnBot(bot, spawnLocations, role, matchId)
	
	local randomIndex = math.random(1, #spawnLocations)
	local randomPart = spawnLocations[randomIndex]
	
	bot:PivotTo(randomPart.CFrame)
	
	local tree = nil
	if string.match(role, "CAPTURER") == "CAPTURER" then
		tree = ReplicatedStorage.CapturerTree:Clone()
	elseif string.match(role, "DEFENDER") == "DEFENDER" then
		tree = ReplicatedStorage.DefenderTree:Clone()
	elseif string.match(role, "ATTACKER") == "ATTACKER" then
		tree = ReplicatedStorage.AttackerTree:Clone()
	elseif string.match(role, "DEFENDER_CAPTURER") then
		tree = ReplicatedStorage.DefenderCapturerTree:Clone()
	end
	
	local instanceBot = pathfindingExecutorModule.Pathfinder.new(bot, role, matchId, tree)

	task.spawn(function()
		instanceBot:RunBot(matchId)
	end)
end

function createBots(matchId)
	local redSpawns = MatchManager[matchId].mapInstance.Spawns.Red:GetChildren()
	local blueSpawns = MatchManager[matchId].mapInstance.Spawns.Blue:GetChildren()

	local players = MatchManager[matchId].playerData.players
	local redPlayerCount = MatchManager[matchId].playerData.redTeamCount
	local bluePlayerCount = MatchManager[matchId].playerData.blueTeamCount
	
	local redBotsToSpawn = MatchManager[matchId].teamSize - redPlayerCount
	local blueBotsToSpawn = MatchManager[matchId].teamSize - bluePlayerCount

	local NumberOfBotsToSpawn = redBotsToSpawn + blueBotsToSpawn
	
	-- Creating Match id # XXX Bots Folder
	local FolderName = "Match #" .. matchId .. " Bots Folder"
	local botsFolder = Instance.new("Folder")
	botsFolder.Name = FolderName
	botsFolder.Parent = workspace.Bots

	for count = 1, NumberOfBotsToSpawn, 1 do
		local bot = bot_Model:Clone()
		bot.Parent = workspace.Bots[FolderName]

		if MatchManager[matchId].playerData.blueTeamCount + MatchManager[matchId].BotData.blueTeamCount > MatchManager[matchId].playerData.redTeamCount + MatchManager[matchId].BotData.redTeamCount then
			CollectionService:AddTag(bot,"Red")	
			local role = AssignRole("red", matchId)
			bot.Name = role .. "BOT"
			spawnBot(bot, redSpawns, role, matchId)
			makeBotDamagableByBot:Fire(bot)
			--table.insert(MatchManager[matchId].BotData.teams.red, bot)
			onBotDied(bot,blueSpawns,redSpawns,matchId, botsFolder)
			MatchManager[matchId].BotData.redTeamCount += 1
		else
			CollectionService:AddTag(bot,"Blue")
			local role = AssignRole("blue", matchId)
			bot.Name = role .. "BOT"
			spawnBot(bot, blueSpawns, role, matchId)
			makeBotDamagableByBot:Fire(bot)
			onBotDied(bot,blueSpawns,redSpawns,matchId, botsFolder)
			MatchManager[matchId].BotData.blueTeamCount += 1
		end
		
		table.insert(MatchManager[matchId].BotData.Bots, bot)
	end
end

function AssignRole(teamColor, matchId)

	--local currentRole = nil
	local roleCounts = MatchManager[matchId].BotData.BotRoleCount[teamColor]
	local roleOrder = nil
	
	if teamColor == "blue" then
		roleOrder = {"BLUECAPTURER", "BLUEDEFENDER_CAPTURER", "BLUEDEFENDER", "BLUEATTACKER"}
	else
		roleOrder = {"REDCAPTURER", "REDDEFENDER_CAPTURER", "REDDEFENDER", "REDATTACKER"}
	end
	
	local capturerRole = (teamColor == "blue") and "BLUECAPTURER" or "REDCAPTURER"
	local defenderRole = (teamColor == "blue") and "BLUEDEFENDER_CAPTURER" or "REDDEFENDER_CAPTURER"

	-- Assign a defender if the capturer is already present
	if roleCounts[capturerRole] > roleCounts[defenderRole] then
		MatchManager[matchId].BotData.BotRoleCount[teamColor][defenderRole] += 1
		print("Assigned Defender for Capturer")
		return defenderRole
	end
	
	local lowestRoleCount = math.huge
	local chosenRole = nil

	for _, role in ipairs(roleOrder) do
		local count = roleCounts[role]
		local isCapturer = (role == capturerRole)
		local isDefenderCapturer = (role == defenderRole)
		
		local isCapturerOccupied = isCapturer and count >= capturerRoleLimit
		
		local isRoleEligible = true
		if isCapturer and count >= capturerRoleLimit then
			isRoleEligible = false
		end
		
		if isDefenderCapturer and count >= defenderRoleLimit then
			isRoleEligible = false
		end
		
		if isRoleEligible and count < lowestRoleCount then
			lowestRoleCount = count
			chosenRole = role
		end
	end

	print("Assigned role:", chosenRole)
	
	MatchManager[matchId].BotData.BotRoleCount[teamColor][chosenRole] += 1

	return chosenRole
end

BotManagerBindableFunction.OnInvoke = function(matchId)
	
	print("-----------------BOT_MANAGER-----------------")
	print("---------------------------------------------")
	print("Creating Bots for Match #" .. matchId)
	local mapName = MatchManager[matchId].mapName

	local BotData = {
		Bots = {},
		BotRoleCount = {
			red = {},
			blue = {},
		},
		blueTeamCount = 0,
		redTeamCount = 0
	}

	MatchManager[matchId].BotData = BotData
	
	createTeamRoles(matchId)
	
	createBots(matchId)
	print(pathfindingExecutorModule.Pathfinder)
	--local FolderName = "Match #" .. matchId .. " Bots Folder"
	--local botsFolder = Instance.new("Folder")
	--botsFolder.Name = FolderName
	--botsFolder.Parent = workspace.Bots
	
	--local redSpawns = MatchManager[matchId].mapInstance.Spawns.Red:GetChildren()
	--local blueSpawns = MatchManager[matchId].mapInstance.Spawns.Blue:GetChildren()
	
	--local dummyBot1 = bot_Model:Clone()
	--dummyBot1.Parent = workspace.Bots[FolderName]

	--CollectionService:AddTag(dummyBot1,"Blue")
	--local role = "BLUECAPTURER"
	--dummyBot1.Name = role .. "BOT"
	--spawnBot(dummyBot1, blueSpawns, role, matchId)
	--makeBotDamagableByBot:Fire(dummyBot1)
	--table.insert(MatchManager[matchId].BotData.Bots, dummyBot1)
	--MatchManager[matchId].BotData.blueTeamCount += 1
	--MatchManager[matchId].BotData.BotRoleCount["blue"][role] += 1
	--onBotDied(dummyBot1,blueSpawns,redSpawns,matchId, botsFolder)
	
	--local dummyBot2 = bot_Model:Clone()
	--dummyBot2.Parent = workspace.Bots[FolderName]
	
	--CollectionService:AddTag(dummyBot2,"Blue")
	--local role = "BLUEDEFENDER_CAPTURER"
	--dummyBot2.Name = role .. "BOT"
	--spawnBot(dummyBot2, blueSpawns, role, matchId)
	--makeBotDamagableByBot:Fire(dummyBot2)
	--table.insert(MatchManager[matchId].BotData.Bots, dummyBot2)
	--MatchManager[matchId].BotData.blueTeamCount += 1
	--MatchManager[matchId].BotData.BotRoleCount["blue"][role] += 1
	--onBotDied(dummyBot2,blueSpawns,redSpawns,matchId, botsFolder)
	
	print("Bot data:", MatchManager[matchId].BotData)
	
	return "Success"
end
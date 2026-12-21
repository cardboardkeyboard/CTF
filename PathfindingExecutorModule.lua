local module = {}

-- SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local CollectionService = game:GetService("CollectionService")

-- EVENTS
local BotPickupFlag = ReplicatedStorage.BotPickupUpFlag :: BindableEvent
local BotDroppedFlagOff = ReplicatedStorage:WaitForChild("BotDroppedFlagOff") :: BindableEvent

-- MODULES
local PathfindingCoordinator = require(ReplicatedStorage.PathfindingCoordinator)
local BehaviorTreeCreator = require(ReplicatedStorage.BehaviorTreeCreator)
local MatchManager = require(ReplicatedStorage.MatchManager)

local Pathfinder = {}
Pathfinder.__index = Pathfinder

------------------------Configuration------------------------
module.Pathfinder = Pathfinder -- holds a reference to the module 
module.PathThread = nil :: thread -- holds the reference to the pathfinding thread used to cancel a bots path
module.SHOOTING_DISTANCE = 30
module.MIN_TARGET_DISTANCE = 55 -- detecting players
module.STOP_CHASE_DISTANCE = 60

------------------------Bullet settings------------------------
module.BULLET_SPEED = 1e6
module.BULLET_LIFETIME = 3
module.SHOOT_COOLDOWN = 1

------------------------Bot States------------------------
local enum States = {
	Chase = "Chase",
	Attack = "Attack",
	Capture = "Capture",
	Defend = "Defend",
	Idle = "Idle",
	Dead = "Dead" -- x_x
}

print(Pathfinder)
print(module)

function module.ShootAtPlayer(targetPos,self)
	self.canShoot = false

	local bullet, linearVelocity = createBullet(self.SeekerPart.CFrame,self)

	-- Set bullet direction and velocity
	local direction = (targetPos.Position - bullet.Position).Unit
	linearVelocity.VectorVelocity = direction * 200

	game.Debris:AddItem(bullet, module.BULLET_LIFETIME)
	
	
	-- TODO: REMOVE THIS THE BULLET DAMAGE IS IN THE BOTDAMAGE ENTITIES SCRIPT 
	---- if bullet touches a human or bot on own team don't detect hit
	--bullet.Touched:Connect(function(hit)
	--	if(module.checkIdentity(hit)) then
	--		if hit.Team == Teams.Blue string.find(self.role,"BLUE") then
	--			--dont do damage
	--		end
	--	end
	--end)
	
	task.delay(module.SHOOT_COOLDOWN, function()
		self.canShoot = true
	end)
end

-- returns the instance of the closest player or bot to the seeker
function module.findClosestEnemy(self, matchId, minTargetDistance) : Instance
	local closestEnemy = nil
	local shortestDistance = math.huge
	local players = MatchManager[matchId].playerData.players

	for _, player in ipairs(players) do

		-- (ignore player teammates) 
		if CollectionService:HasTag(self.Bot, "Blue") and player.Team == Teams.Blue or
			CollectionService:HasTag(self.Bot, "Red") and player.Team == Teams.Red then
			continue
		end
		
		local playerPart = player.Character:FindFirstChild("HumanoidRootPart")
		
		-- Edge case: if the player dies or leaves the game, then the bot will still have the player in its memory
		if not playerPart then
			continue
		end

		-- check if the bot is within a certain distance of the player
		local distance = module.Distance(self.SeekerPart.Position, playerPart.Position,self)

		if distance <= minTargetDistance and distance < shortestDistance then
			shortestDistance = distance
			closestEnemy = player
			print("minTargetDistance: ",minTargetDistance)
			print("Closest player is: ", closestEnemy.Name, ". distance to player", distance)
		end
	end

	-- if closestEnemy is a Player then return closestEnemy
	if closestEnemy ~= nil then
		return closestEnemy
	end

	-- if no close player is found, then find the closest bot

	local bots = MatchManager[matchId].BotData.Bots

	for _, bot in pairs(bots) do
		-- ignore teammate bots
		if CollectionService:HasTag(self.Bot, "Blue") and CollectionService:HasTag(bot, "Blue") or
			CollectionService:HasTag(self.Bot, "Red") and CollectionService:HasTag(bot, "Red") then
			continue
		end
		
		local botPart = bot:FindFirstChild("HumanoidRootPart") :: Part
		if not botPart or not self.SeekerPart then 
			continue 
		end
		local distance = module.Distance(self.SeekerPart.Position, botPart.Position,self)
		
		--print("Distance",distance, "minimum target distance: ", module.MIN_TARGET_DISTANCE)
		
		if distance <= minTargetDistance and distance < shortestDistance then
			shortestDistance = distance
			closestEnemy = bot
			--print("Closest bot is: ", closestEnemy.Name)
		end
	end

	return closestEnemy
end

function module.MoveAlongPath(path,self)
	--print("Moving along path....")
	if not path or #path == 0 then
		print("Executor: Path is empty or invalid.")
		return
	end

	--module.speed = 10
	self.isMoving = true
	--print("Starting Path...")

	for _, node in ipairs(path) do

		if self.isMoving == false then 
			return
		end

		--if node.isPortal then
		--	print("--- Portal Transition to Floor " .. tostring(node.Floor) .. " ---")
		--	BoT.Position = targetPosition
		--	task.wait(0.5)
		--	continue
		--end

		self.humanoid:MoveTo(node.Position)
		local reached = self.humanoid.MoveToFinished:Wait()
	end
	self.isMoving = false

	-- need to figure out a way to find out when a bot has reached the end of a path

	--print("Executor: Movement complete.")
end

function module.Distance(VectorA : Position, VectorB : Position,self)
	local newX = math.pow((VectorA.X - VectorB.X), 2)
	local newY = math.pow((VectorA.Y - VectorB.Y), 2)
	local newZ = math.pow((VectorA.Z - VectorB.Z), 2)
	local sumOfDifferences = newX + newY + newZ
	local distance = math.sqrt(sumOfDifferences)
	return distance
end

function module.GetDefenderPatrolPath(self)
	local flagPart = nil
	if string.find(self.role, "BLUE") then
		flagPart = self.blueFlagBasePart
	elseif string.find(self.role, "RED") then
		flagPart = self.redFlagBasePart
	end

	if not flagPart then
		warn("Defender: no flag base found for role " .. tostring(self.role))
		return nil
	end

	local flagPos
	if flagPart:IsA("Model") then
		local cf, _ = flagPart:GetBoundingBox()
		flagPos = cf.Position
	else
		flagPos = flagPart.Position
	end

	local NUM_POINTS = 8
	local ORBIT_RADIUS = 10
	local MIN_RADIUS = 4
	local REACHED_DIST = 8  -- slightly generous so it always advances

	if not self.patrolIndex then
		self.patrolIndex = math.random(1, NUM_POINTS)
	end

	-- helper: get the world position of an orbit index
	local function getOrbitPoint(idx)
		local angle = (idx - 1) * (2 * math.pi / NUM_POINTS)
		return Vector3.new(
			flagPos.X + math.cos(angle) * ORBIT_RADIUS,
			self.SeekerPart.Position.Y,
			flagPos.Z + math.sin(angle) * ORBIT_RADIUS
		)
	end

	-- always check distance to the CURRENT orbit point and advance if close
	local currentPoint = getOrbitPoint(self.patrolIndex)
	local distToCurrent = (self.SeekerPart.Position - currentPoint).Magnitude
	if distToCurrent < REACHED_DIST then
		-- advance to next point
		self.patrolIndex = (self.patrolIndex % NUM_POINTS) + 1
		currentPoint = getOrbitPoint(self.patrolIndex)
	end

	-- try current index first, then scan forward if blocked
	for pointOffset = 0, NUM_POINTS - 1 do
		local idx = ((self.patrolIndex + pointOffset - 1) % NUM_POINTS) + 1
		local candidate = getOrbitPoint(idx)

		local separation = module.GetSeparationOffset(self)
		local path = PathfindingCoordinator.FindGlobalPath(
			self.SeekerPart.Position, 
			candidate + separation,
			self.gridInstance
		)

		if path and #path > 1 then
			self.patrolIndex = idx  -- lock in whichever point we found a path to
			return path
		end
	end

	return PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, flagPos, self.gridInstance)

end

function module.getFlagPath(self, matchId)

	local path = nil

	if not self.redFlagBasePart or not self.blueFlagBasePart then
		warn("Flag parts missing; retrying next tick.")
		return nil
	end

	local enemyBasePart = nil :: Part
	local teamBasePart = nil :: Part
	local flagtool = nil

	-- assign variable to enemy and team base parts and flag tools based on bot's team
	if CollectionService:HasTag(self.Bot, "Red") then

		enemyBasePart = self.blueFlagBasePart
		teamBasePart = self.redFlagBasePart
		flagtool = self.Bot:FindFirstChild("blueflag") :: Tool

	elseif CollectionService:HasTag(self.Bot, "Blue") then

		enemyBasePart = self.redFlagBasePart
		teamBasePart = self.blueFlagBasePart
		flagtool = self.Bot:FindFirstChild("redflag") :: Tool
	end

	-- 1. if flagtool is nil then go to enemy base
	if flagtool == nil then
	
		-- 2. if the flagtool is nil and the bot is close to the enemy flag then go to team base(pick up flag))
		if module.Distance(self.SeekerPart.Position, enemyBasePart.Position) < 18 then
			--print(self.Bot.Name .." is close to ".. enemyBasePart.Parent.Name .." base. Going to " .. teamBasePart.Parent.Name .." base.")
			local separation = module.GetSeparationOffset(self)
			local adjustedTarget = teamBasePart.Position + separation

			path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)
			-- fire event when bot captures the flag
			BotPickupFlag:Fire(self.Bot, enemyBasePart.Parent, matchId)
			return path
		end
		local separation = module.GetSeparationOffset(self)
		local adjustedTarget = enemyBasePart.Position + separation

		path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)
		--print("Going to ".. enemyBasePart.Parent.Name .." base.")
		return path

		-- 3. if the flagtool is equipped then go to team base
	elseif flagtool ~= nil then

		-- 4. if the flagtool is equipped and the bot is close to the team base then go to enemy base(drop off flag))
		if module.Distance(self.SeekerPart.Position, teamBasePart.Position) < 18 then
			print(self.Bot.Name .." is close to ".. teamBasePart.Parent.Name .." base. Going to " .. enemyBasePart.Parent.Name .." base.")
			local separation = module.GetSeparationOffset(self)
			local adjustedTarget = teamBasePart.Position + separation

			path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)
			-- fire event when bot drops off the flag
			BotDroppedFlagOff:Fire(self.Bot, enemyBasePart.Parent ,matchId)
			return path
		end

		--print(self.Bot.Name .." is going to ".. teamBasePart.Parent.Name .." base.")
		local separation = module.GetSeparationOffset(self)
		local adjustedTarget = teamBasePart.Position + separation

		path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)
		print("Going to ".. teamBasePart.Parent.Name .." base.")
		print(MatchManager[matchId])
		return path
	end
end

function module.FindPointAroundPlayer(playerPart : Part,self, distanceFromPlayer)

	local MAX_ATTEMPTS = 100
	local bestTarget = nil
	local attempts = 0

	while not bestTarget and attempts < MAX_ATTEMPTS do
		attempts += 1

		-- pick random angle in 2pi radians. 2 * pi is equivalent to 360 degrees
		local angleRad = math.random() * 2 * math.pi -- radians

		-- random distance from the player (0-10 studs away)
		local distance = math.random(0,distanceFromPlayer)

		-- convert to Cartesian coordinates	
		local offset = Vector3.new(
			math.cos(angleRad) * distance,
			0,
			math.sin(angleRad) * distance
		)

		-- candidate point around player
		local candidate = playerPart.Position + offset
		-- try to get a path to the candidate
		local testPath = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, candidate, self.gridInstance)

		if testPath and #testPath > 0 then
			bestTarget = candidate
			break
		end
	end

	return bestTarget
end

--function module.Bot_Logic(self, matchId)

--	local path = nil -- THE PATH VARIABLE IS THE TABLE OF NODES WHERE THE BOT TRAVELS

--	if self.roleIndex == 1 and self.canShoot then

--		-- roll a dice to see if we hit
--		local hitChance = 0.5
--		local randomValue = math.random()
		
--		local playerPart = nil
--		--print("shooting target: " .. self.ACTIVE_TARGET_PLAYER.Name)
--		if module.checkIdentity(self.ACTIVE_TARGET_PLAYER) then
--			local char = nil
--			if self.ACTIVE_TARGET_PLAYER:IsA("Player") then
--				char = self.ACTIVE_TARGET_PLAYER.Character  -- Player object
--			else
--				char = self.ACTIVE_TARGET_PLAYER  -- already a character model
--			end
--			if char then
--				playerPart = char:FindFirstChild("HumanoidRootPart")
--			end
--		else
--			if self.ACTIVE_TARGET_PLAYER then
--				playerPart = self.ACTIVE_TARGET_PLAYER:FindFirstChild("HumanoidRootPart")
--			end
--		end
--		if playerPart == nil then
--			self.ACTIVE_TARGET_PLAYER = nil
--			self.roleIndex = self.defaultRoleIndex
--			return	
--		end 
		
--		if randomValue <= hitChance then
--			-- if we hit, deal damage to the player
--			module.ShootAtPlayer(playerPart, self)
--			--print("Shooting At Player....")
--		end

--		if module.Distance(self.SeekerPart.Position, playerPart.Position) > module.SHOOTING_DISTANCE then -- chase them

--			self.roleIndex = 2
--			print("Chasing Player....")

--			-- stops the path
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)
--		end

--		---- CHASE LOGIC, if target found and not its not an active target player
--	elseif self.roleIndex == 2 then
		
--		local playerPart = nil
--		if(module.checkIdentity(self.ACTIVE_TARGET_PLAYER)) then
--			local char = self.ACTIVE_TARGET_PLAYER.Character
--			if char then
--				playerPart = char:FindFirstChild("HumanoidRootPart") :: Part
--			end
--		else
--			if self.ACTIVE_TARGET_PLAYER then
--				playerPart = self.ACTIVE_TARGET_PLAYER:FindFirstChild("HumanoidRootPart") :: Part
--			end
--		end
--		if playerPart == nil then 
--			self.ACTIVE_TARGET_PLAYER = nil
--			self.roleIndex = self.defaultRoleIndex
--			self.isMoving = false
--			return 
--		end 
--		-- if we have a current target and they are within shooting range and we can shoot then attack
--		if module.Distance(self.SeekerPart.Position, playerPart.Position) < module.SHOOTING_DISTANCE and self.canShoot then
--			-- if we have a current target, attack them
--			--print("Attacking target: " .. self.ACTIVE_TARGET_PLAYER.Name)

--			self.roleIndex = 1

--			-- stops the path	
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)

--			--print("Attacking Player....")

--			return -- stop chasing, and start attacking
--		end

--		if self.role == "BLUEATTACKER" or self.role == "REDATTACKER" then
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)

--			-- if the player is too far away, stop chasing and start capturing
--		elseif module.Distance(self.SeekerPart.Position, playerPart.Position) > module.STOP_CHASE_DISTANCE then

--			-- if there are more points on your team then defend your flag instead of attack
--			self.ACTIVE_TARGET_PLAYER = nil
--			self.roleIndex = self.defaultRoleIndex

--			--if blueScore.Value > redScore.Value then
--			--	module.current_state = States.Defend
--			--	print("Blue Team has more points, defending flag.")
--			--else
--			--	module.current_state = States.Capture
--			--	print("Red Team has more or the same points, capturing flag.")
--			--end
--			print("Player too far away, stopping chase.")

--			-- stops the path
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)

--			return 
--		end


--		local bestTarget = module.FindPointAroundPlayer(playerPart,self,module.SHOOTING_DISTANCE)

--		-- fallback: if no valid random point found, stop
--		if not bestTarget then
--			return -- hold position
--		end
		
--		local separation = module.GetSeparationOffset(self)
--		local adjustedTarget = bestTarget + separation

--		-- final path to target
--		local path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)

--		-- TODO: make the isMoving variable more intuitive cause after each state change it will be true I think
--		-- so making it false is needed. not sure?

--		if path then
--			-- cancel old path if needed
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)

--			task.spawn(module.MoveAlongPath, path,self)
--		end
--		-- CAPTURING LOGIC
--	elseif self.roleIndex == 3 then

--		--print("Capturing Flag....")

--		-- TODO: IF OUR FLAG IS PICKED UP BY A BOT ON THE OTHER TEAM, we need to reassign the bot role to attack the flag holder, 
--		--       IF THERE ARE NO ATTACKERS
--		-- TODO: IF WE PICK UP THE FLAG AND WE ARE NOT THE HOLDER, WE NEED TO REASSIGN THE CURRENT BOT TO DEFEND THE FLAG HOLDER

--		-- check if a player is found to change the role
--		local playerFound = module.findClosestEnemy(self, matchId,module.MIN_TARGET_DISTANCE)  -- at the start, it will be nil until a player is found

--		-- if we found a player, we need to go chase them down and attack them
--		if playerFound then
--			--print("player found", playerFound.Name)
--			self.ACTIVE_TARGET_PLAYER = playerFound

--			self.roleIndex = 2
--			-- stop the current path if it's still moving and cancel the tween(animation)
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)
--			--print("Chasing target: " .. self.ACTIVE_TARGET_PLAYER.Name)
--		else
--			if not self.isMoving then
--				local path = module.getFlagPath(self, matchId)
--				print("Path result:",path)
--				if path and #path > 2 then  -- ignore tiny 1-2 node paths
--					task.spawn(module.MoveAlongPath, path, self)
--				end
--			end
--			-- if no player is found, we need to go to the flag
--			--local path = module.getFlagPath(self, matchId)
--			----print("path result: ",path)
--			--print("Path of flag capturer: ", path)
--			--if path then
--			--	task.spawn(module.MoveAlongPath, path, self)
--			--else
--			--	--warn("Flag Path Is Nil")
--			--end
--		end

--		-- TODO: I THINK WE CAN GET RID OF THIS NOT SELF.ISMOVING BOOLEAN CONDITION BECAUSE WE SET IT TO FALSE IN EACH ROLE CHANGE
--	elseif self.roleIndex == 4 and not self.isMoving then
--		--elseif module.current_state == States.Defend and not self.isMoving then

--		--print("Defending flag....")
--		local path = module.GetDefenderPatrolPath(self)
--		if path then

--			-- this will call func and pass it the path
--			task.spawn(module.MoveAlongPath, path,self)
--		end

--		local playerFound = module.findClosestEnemy(self, matchId, module.MIN_TARGET_DISTANCE) 

--		-- right here is where the bot would have to attack the player
--		if playerFound then
--			self.ACTIVE_TARGET_PLAYER = playerFound

--			self.roleIndex = 2

--			-- stop the current path if it's still moving and cancel the tween(animation)
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)
--			print("Chasing target: " .. self.ACTIVE_TARGET_PLAYER.Name)
--		end
--	elseif self.roleIndex == 5 then
--		-- check for nearby enemies first
--		local playerFound = module.findClosestEnemy(self, matchId, 100)

--		if playerFound then
--			-- get the HumanoidRootPart whether it's a player or bot
--			local foundPart = nil
--			if playerFound:IsA("Player") then
--				local char = playerFound.Character
--				if char then
--					foundPart = char:FindFirstChild("HumanoidRootPart")
--				end
--			else
--				foundPart = playerFound:FindFirstChild("HumanoidRootPart")
--			end

--			if foundPart then
--				local dist = module.Distance(self.SeekerPart.Position, foundPart.Position)

--				if dist < module.SHOOTING_DISTANCE and self.canShoot then
--					print(playerFound.Name," in shooting distance")
--					self.roleIndex = 1
--					self.ACTIVE_TARGET_PLAYER = playerFound 
--					self.isMoving = false
--					return
--				end

--				-- if close enough, switch to chase
--				if dist < module.MIN_TARGET_DISTANCE then
--					--print(playerFound.Name," in min distance")
--					self.ACTIVE_TARGET_PLAYER = playerFound 
--					self.roleIndex = 2
--					self.isMoving = false
--					self.humanoid:MoveTo(self.SeekerPart.Position)
--					print("Chasing target: " .. playerFound.Name)
--					return
--				end
--			end
--		end

--		-- no enemy within close range; search farther to move toward them
--		if self.isMoving then return end  -- don't recalculate path mid-walk

--		local distantEnemy = module.findClosestEnemy(self, matchId, 500)
--		local targetPart = nil

--		if distantEnemy then
--			if distantEnemy:IsA("Player") then
--				local char = distantEnemy.Character
--				if char then targetPart = char:FindFirstChild("HumanoidRootPart") end
--			else
--				targetPart = distantEnemy:FindFirstChild("HumanoidRootPart")
--			end
--		end

--		local bestTarget = nil
--		if targetPart then
--			-- move toward the distant enemy's position
--			bestTarget = module.FindPointAroundPlayer(targetPart, self, 20)
--		end

--		if not bestTarget then
--			-- fallback: wander randomly if no enemy found anywhere
--			bestTarget = module.FindPointAroundPlayer(self.SeekerPart, self, 200)
--		end

--		if not bestTarget then
--			return
--		end

--		local separation = module.GetSeparationOffset(self)
--		local adjustedTarget = bestTarget + separation

--		local path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)

--		if path then
--			self.isMoving = false
--			self.humanoid:MoveTo(self.SeekerPart.Position)
--			task.spawn(function()
--				module.MoveAlongPath(path, self)
--			end)
--		end
--	elseif self.roleIndex == 6 then
--		-- find the capturer bot on the same team
--		local capturerBot = nil
--		local teamBots = MatchManager[matchId].BotData.Bots
--		local isBlue = CollectionService:HasTag(self.Bot, "Blue")

--		for _, bot in pairs(teamBots) do
--			if bot == self.Bot then continue end  -- skip self
--			if not bot.Parent then continue end   -- skip destroyed bots

--			local sameTeam = (isBlue and CollectionService:HasTag(bot, "Blue")) or
--				(not isBlue and CollectionService:HasTag(bot, "Red"))

--			local isCapturer = string.find(bot.Name, "CAPTURER") ~= nil  -- flexible name match

--			if sameTeam and isCapturer then
--				capturerBot = bot
--				--print("Found capturer bot:", capturerBot.Name)
--				break
--			end
--		end

--		if capturerBot then
--			local capturerPart = capturerBot:FindFirstChild("HumanoidRootPart")

--			if capturerPart then
--				-- shoot/chase any nearby enemies first
--				local playerFound = module.findClosestEnemy(self, matchId,module.MIN_TARGET_DISTANCE)
--				if playerFound then
--					local foundPart = nil
--					if playerFound:IsA("Player") then
--						local char = playerFound.Character
--						if char then foundPart = char:FindFirstChild("HumanoidRootPart") end
--					else
--						foundPart = playerFound:FindFirstChild("HumanoidRootPart")
--					end

--					if foundPart then
--						local dist = module.Distance(self.SeekerPart.Position, foundPart.Position)

--						-- shoot if in range
--						if dist < module.SHOOTING_DISTANCE and self.canShoot then
--							print("Defender protecting capturer, shooting:", playerFound.Name)
--							module.ShootAtPlayer(foundPart, self)
--						end

--						-- chase if close enough
--						if dist < module.MIN_TARGET_DISTANCE then
--							self.ACTIVE_TARGET_PLAYER = playerFound
--							self.roleIndex = 2
--							self.isMoving = false
--							self.humanoid:MoveTo(self.SeekerPart.Position)
--							return
--						end
--					end
--				end

--				-- no enemies nearby, follow the capturer
--				if self.isMoving then return end  -- don't spam paths

--				local distToCapturer = (self.SeekerPart.Position - capturerPart.Position).Magnitude

--				if distToCapturer > 10 then
--					-- pick a point close to the capturer (tight radius so it actually follows)
--					local angle = math.random() * 2 * math.pi
--					local offset = Vector3.new(math.cos(angle) * 5, 0, math.sin(angle) * 5)
--					local followTarget = capturerPart.Position + offset

--					local path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, followTarget, self.gridInstance)
--					if path then
--						task.spawn(function()
--							module.MoveAlongPath(path, self)
--						end)
--					end
--				end
--			end
--		else
--			-- capturer is gone, fall back to exploring
--			print("Capturer not found, switching to explore")
--			self.roleIndex = 5
--		end
--	end
--	-- Kill me, end my suffering lol. - said the bot.
--end

function createBullet(bulletSpawn : CFrame,self)
	
	-- instantiate bullet
	local bullet = Instance.new("Part")
	bullet.Size = Vector3.new(0.6, 0.6, 0.6)
	bullet.Name = "Bullet"
	bullet.Color = Color3.new(27, 42, 53)
	bullet.Material = Enum.Material.Neon
	bullet.Shape = Enum.PartType.Ball
	bullet.Anchored = false
	bullet.CanCollide = false
	bullet.CFrame = bulletSpawn
	bullet.Parent = workspace

	if string.find(self.role,"BLUE") then
		bullet:SetAttribute("Team", "Blue")
	end
	
	if string.find(self.role,"RED") then
		bullet:SetAttribute("Team", "Red")
	end

	
	-- Required attachment for LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Parent = bullet

	local linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Attachment0 = attachment
	linearVelocity.ForceLimitsEnabled = true
	linearVelocity.MaxForce = math.huge
	linearVelocity.Parent = bullet

	return bullet, linearVelocity
end

function module.getEnemyPart(self, enemyFound)
	-- PRECONDITIONS: 
	-- 1. CHECK IF AN ENEMY IS FOUND
	-- 2. CHECK IF PART IS PLAYER OR BOT
	-- 3. CHECK IF PART IS DESTROYED OR LOST
	local playerPart = nil

	if module.checkIdentity(self.ACTIVE_TARGET_PLAYER) then 
		local char = self.ACTIVE_TARGET_PLAYER.Character
		if char then
			print("TARGET IS A PLAYER")
			playerPart = char:FindFirstChild("HumanoidRootPart")
		end
	else
		print("TARGET IS A BOT")
		playerPart = self.ACTIVE_TARGET_PLAYER:FindFirstChild("HumanoidRootPart")
	end

	-- Target lost or destroyed — REVERT TO THE TOP OF THE FUNCTION
	if playerPart == nil then
		self.ACTIVE_TARGET_PLAYER = nil
		--self.roleIndex = self.defaultRoleIndex
		self.isMoving = false
		return nil
	end
	
	return playerPart
end

function module.chasePlayer(self, playerPart)
	
	-- precondition to prevent repeated calls everytime a target is getting shot attacked
	if self.isMoving then
		return
	end
	
	local bestTarget = module.FindPointAroundPlayer(playerPart, self, module.SHOOTING_DISTANCE)
	if not bestTarget then
		return  -- hold position while target is nearby
	end

	local separation = module.GetSeparationOffset(self)
	local adjustedTarget = bestTarget + separation

	local path = PathfindingCoordinator.FindGlobalPath(self.SeekerPart.Position, adjustedTarget, self.gridInstance)
	--print(path)
	if path then
		self.isMoving = false
		self.humanoid:MoveTo(self.SeekerPart.Position)
		print("Chasing target: " .. self.ACTIVE_TARGET_PLAYER.Name)
		task.spawn(module.MoveAlongPath, path, self)
		return 
	end
end

function Pathfinder.new(botInstance, role, matchId, treeFolder)
	
	local self = setmetatable({}, Pathfinder)
	local current_map = MatchManager[matchId].mapName
	local captureArea = workspace.Maps[current_map]:FindFirstChild("CaptureArea")
	local flagsFolder = captureArea and captureArea:FindFirstChild("Flags")
	local blueFlagModel = flagsFolder and flagsFolder:FindFirstChild("blue flag")
	local redFlagModel = flagsFolder and flagsFolder:FindFirstChild("red flag")
	self.blueFlagBasePart = blueFlagModel and blueFlagModel:FindFirstChild("base")
	self.redFlagBasePart = redFlagModel and redFlagModel:FindFirstChild("base")

	self.Bot = botInstance
	self.SeekerPart = botInstance:FindFirstChild("HumanoidRootPart")
	self.humanoid = botInstance:FindFirstChild("Humanoid")

	self.isMoving = false
	self.canShoot = true
	print(treeFolder)
	
	local BTree = BehaviorTreeCreator:Create(treeFolder)
	self.BTree = BTree
	local isRed = CollectionService:HasTag(botInstance, "Red")
	--self.matchId = matchId
	self.Blackboard = {
		--ACTIVE_TARGET_PLAYER = nil,
		matchId       = matchId,
		--searchRadius = 500,
		--isRed         = isRed,
		--isBlue        = not isRed,
		--enemyBasePart = isRed and self.blueFlagBasePart or self.redFlagBasePart,
		--teamBasePart  = isRed and self.redFlagBasePart  or self.blueFlagBasePart,
	}
	self.role = role
	self.ACTIVE_TARGET_PLAYER = nil
	self.gridInstance = MatchManager[matchId].gridInstance

	if self.role == "REDATTACKER" or self.role == "BLUEATTACKER" then
		--self.roleIndex = 5
		--self.defaultRoleIndex = 5
		self.humanoid.WalkSpeed = math.random(10, 15)
		self.searchRadius = module.MIN_TARGET_DISTANCE
	elseif self.role == "REDDEFENDER" then
		--self.roleIndex = 4
		--self.defaultRoleIndex = 4
		self.humanoid.WalkSpeed = math.random(10, 20)
	elseif self.role == "BLUEDEFENDER" then
		--self.roleIndex = 4
		--self.defaultRoleIndex = 4
		self.humanoid.WalkSpeed = math.random(10, 20)
	elseif self.role == "REDCAPTURER" or self.role == "BLUECAPTURER" then
		--self.roleIndex = 3
		--self.defaultRoleIndex = 3
		--self.humanoid.WalkSpeed = math.random(6,7)
		--self.humanoid.WalkSpeed = math.random(11,14)

		self.humanoid.WalkSpeed = 10
	elseif self.role == "REDDEFENDER_CAPTURER" or self.role == "BLUEDEFENDER_CAPTURER" then
		--self.roleIndex = 6
		--self.defaultRoleIndex = 6
		self.humanoid.WalkSpeed = math.random(11,15)
	end

	--if current_map == "Area51" then
	--	self.SHOOTING_DISTANCE = 15
	--end
	
	print(self)

	return self
end

local GameStatus = require(game.ReplicatedStorage.GameStatus)

-- automatically passes self as the first argument
function Pathfinder:RunBot(matchId)
	task.spawn(function()
		
		while task.wait(0.3) do
			
			local matchStatus = MatchManager[matchId].status
			
			if matchStatus == GameStatus.GameOver then
				print("Match is over, bots are no longer moving")
				return
			end
			
			if self.SeekerPart == nil then
				warn("BOT HAS NO HUMANOIDROOTPART")
			end

			if matchStatus == GameStatus.InProgress then
				warn("CANNOT RUN BOT BECAUSE MATCH HAS NOT STARTED")
			end

			if self.SeekerPart and matchStatus == GameStatus.Started then
				--module.Bot_Logic(self, matchId) 
				self.BTree:Run(self)
			end
			
		end
	end)
end

function module.GetSeparationOffset(self)
	local separationRadius = 6
	local separationForce = Vector3.new(0, 0, 0)

	for _, bot in ipairs(workspace.Bots:GetChildren()) do
		if bot == self.Bot then continue end

		local otherHRP = bot:FindFirstChild("HumanoidRootPart")
		if not otherHRP then continue end

		local diff = self.SeekerPart.Position - otherHRP.Position
		local dist = diff.Magnitude

		if dist < separationRadius and dist > 0 then
			-- closer = stronger push
			separationForce += diff.Unit * (separationRadius - dist)
		end
	end

	return separationForce
end


-- checks player identity
function module.checkIdentity(model)
	
	if model == nil then
		return false
	end
	
	return model:IsA("Player") 
end

return module
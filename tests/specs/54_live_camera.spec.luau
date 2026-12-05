-- Caméra du match (hôte et « Regarder ») : le terrain doit rester visible à
-- tous les niveaux du stade. Bug du 05/12 : la caméra était placée derrière
-- la tribune sud ; dès le niveau 3, le toit de cette tribune cachait tout.
local S = H.boot(MODULES)
local WorldConfig = mock.run(MODULES.WorldConfig)
local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)
local gui = H.startClient(MODULES, p)
local Replay = mock.run(MODULES.Client_MatchReplayController)

local HALF_L = WorldConfig.PITCH_SIZE.X / 2
local HALF_W = WorldConfig.PITCH_SIZE.Y / 2

local function pitchOrigin()
	local layout = WorldConfig.LAYOUT.Pitch
	return WorldConfig.getPlotCFrame(S.ClubService.GetSlot(p)) * CFrame.new(layout.x, WorldConfig.PLOT_GROUND_TOP, layout.z)
end

local function play()
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	H.fire(p, "RequestMatch", "ai", "Balanced")
end

-- Pièces visibles des tribunes du club (le Model « Stands » le plus proche du terrain).
local function standParts(origin: CFrame)
	local best, bestDistance = nil, math.huge
	for _, d in workspace:GetDescendants() do
		if d.Name == "Stands" and d:IsA("Model") then
			for _, part in d:GetDescendants() do
				if part:IsA("BasePart") then
					local distance = (part.CFrame.Position - origin.Position).Magnitude
					if distance < bestDistance then
						best, bestDistance = d, distance
					end
					break
				end
			end
		end
	end
	local parts = {}
	if best then
		for _, part in best:GetDescendants() do
			if part:IsA("BasePart") and (part.Transparency or 0) < 0.95 then
				table.insert(parts, part)
			end
		end
	end
	return parts
end

-- Le segment œil → cible traverse-t-il une pièce (boîte orientée) ?
local function blockedBy(eye: Vector3, target: Vector3, parts)
	for _, part in parts do
		local inverse = part.CFrame:Inverse()
		local half = part.Size / 2
		for i = 1, 39 do
			local point = inverse * (eye + (target - eye) * (i / 40))
			if math.abs(point.X) < half.X and math.abs(point.Y) < half.Y and math.abs(point.Z) < half.Z then
				return part
			end
		end
	end
	return nil
end

H.test("caméra du match : le terrain est visible à chaque niveau du stade", function()
	local origin = pitchOrigin()
	for level = 1, 5 do
		data.buildings.Stands = level
		S.ClubService.RefreshPlot(p)
		local parts = standParts(origin)
		H.ok(#parts > 0, "niveau " .. level .. " : tribunes construites")
		play()
		H.ok(Replay.IsPlaying(), "niveau " .. level .. " : match lancé")
		H.frames(20)
		local camera = workspace.CurrentCamera
		H.eq(camera.CameraType, Enum.CameraType.Scriptable, "niveau " .. level .. " : caméra de match")
		local eye = camera.CFrame.Position
		local localEye = origin:Inverse() * eye
		H.ok(localEye.Y > 20, "niveau " .. level .. " : vue d'en haut")
		H.ok(localEye.Z > -(HALF_W + WorldConfig.PITCH_RUNOFF) + 3.5, "niveau " .. level .. " : devant les toits (y compris le stade Blender)")
		-- Coins, centre et milieu des lignes : rien entre la caméra et le gazon.
		for _, xz in { { 0, 0 }, { -HALF_L, -HALF_W }, { HALF_L, -HALF_W }, { -HALF_L, HALF_W }, { HALF_L, HALF_W }, { 0, -HALF_W }, { 0, HALF_W } } do
			local target = origin * Vector3.new(xz[1], 1, xz[2])
			local part = blockedBy(eye, target, parts)
			H.ok(part == nil, "niveau " .. level .. " : vue dégagée vers (" .. xz[1] .. ", " .. xz[2] .. ")" .. (if part then " cachée par " .. part.Name else ""))
		end
		-- La caméra regarde vers le terrain (vers le nord et vers le bas).
		local look = camera.CFrame.LookVector
		local localLook = origin:Inverse() * (eye + look) - localEye
		H.ok(localLook.Y < -0.3 and localLook.Z > 0.3, "niveau " .. level .. " : tournée vers le terrain")
		Replay.Skip()
		H.click(gui, "Continuer")
	end
end)

H.test("caméra du match : même position calculée que la vue TV des spectateurs", function()
	local eye, focus = Replay.CameraFrame(10, 40, -30)
	H.eq(eye.X, 10, "suit le ballon sur la longueur")
	H.ok(eye.Z > -(HALF_W + WorldConfig.PITCH_RUNOFF) + 3.5, "devant les tribunes")
	H.ok(math.abs(focus.X) <= HALF_L and math.abs(focus.Z) <= HALF_W, "vise le terrain")
end)

H.finish()

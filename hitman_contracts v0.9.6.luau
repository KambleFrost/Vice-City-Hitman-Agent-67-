--!nonstrict
-- Hitman Contracts 0.9.6 for VISE. Click the Contracts phone app for your record (click again to start or stop; F8 also works). Reply to "Unknown Number" in the phone.
-- Needs scripts/lib: phone_comms, npc_director, world_nav, game_ui (+ its helpers), vise_helpers for car trips.

-- on-screen status, so you can see the script is alive even if the phone isn't working
vise.log("hitman: version 0.9.6")
local notice, noticeLeft = "", 0
local function show(text, seconds)
    notice, noticeLeft = "Hitman: " .. text, seconds or 8
    vise.log(notice)
end
local mark = nil
local inPhoto = nil   -- what to print while a photo is up
vise.ui.on_hud(function()
    if inPhoto then
        -- a printed photo: dimmed surroundings, white border, caption underneath
        local ui = vise.ui
        local w, h = ui.viewport_size()
        local l, r, t, b = w * 0.3, w * 0.7, h * 0.11, h * 0.82
        local edge, foot = 16, h * 0.13
        local ol, or_, ot, ob = l - edge, r + edge, t - edge, b + foot
        ui.draw_rect(0, 0, w, ot, 0.03, 0.03, 0.04, 0.92)
        ui.draw_rect(0, ob, w, h - ob, 0.03, 0.03, 0.04, 0.92)
        ui.draw_rect(0, ot, ol, ob - ot, 0.03, 0.03, 0.04, 0.92)
        ui.draw_rect(or_, ot, w - or_, ob - ot, 0.03, 0.03, 0.04, 0.92)
        ui.draw_rect(ol, ot, or_ - ol, edge, 0.95, 0.94, 0.9, 1)
        ui.draw_rect(ol, t, edge, b - t, 0.95, 0.94, 0.9, 1)
        ui.draw_rect(r, t, edge, b - t, 0.95, 0.94, 0.9, 1)
        ui.draw_rect(ol, b, or_ - ol, foot, 0.95, 0.94, 0.9, 1)
        ui.draw_text(ol, ot - 30, "For Agent 67, from Unknown Number", 1, 1, 1, 1)
        local red, ink = { 0.75, 0.12, 0.18 }, { 0.08, 0.08, 0.1 }
        ui.draw_text(l, b + 14, "CASE FILE #" .. inPhoto.file, red[1], red[2], red[3], 1)
        ui.draw_text(l, b + 42, "SUBJECT    " .. inPhoto.desc, ink[1], ink[2], ink[3], 1)
        ui.draw_text(l, b + 68, "LAST SEEN  " .. inPhoto.place, ink[1], ink[2], ink[3], 1)
        ui.draw_text(l, b + 94, "FEE        $" .. inPhoto.fee, ink[1], ink[2], ink[3], 1)
        local stamp = "CONFIDENTIAL"
        local sw, sh = ui.measure_text(stamp)
        local sx, sy = r - sw - 18, b + 12
        ui.draw_rect(sx - 8, sy - 4, sw + 16, 2, red[1], red[2], red[3], 1)
        ui.draw_rect(sx - 8, sy + sh + 4, sw + 16, 2, red[1], red[2], red[3], 1)
        ui.draw_text(sx, sy, stamp, red[1], red[2], red[3], 1)
        -- shutter closes, then the flash fades
        if inPhoto.age < 0.12 then
            ui.draw_rect(0, 0, w, h, 0, 0, 0, 1)
        elseif inPhoto.age < 0.55 then
            ui.draw_rect(0, 0, w, h, 1, 1, 1, (0.55 - inPhoto.age) / 0.43)
        elseif inPhoto.left < 0.25 then
            ui.draw_rect(0, 0, w, h, 0, 0, 0, 1 - math.max(0, inPhoto.left) / 0.25)
        end
    end
    if mark and not inPhoto then
        local ui = vise.ui
        local w, h = ui.viewport_size()
        local cx, cy = mark.x * w, mark.y * h + math.sin(mark.t * 4) * 3
        local label = "TARGET  " .. mark.dist .. " m"
        local tw, th = ui.measure_text(label)
        local bw, bh = tw + 24, th + 10
        local left, top = cx - bw / 2, cy - bh - 16
        ui.draw_rect(left, top, bw, bh, 0.05, 0.05, 0.07, 0.8, 4)
        ui.draw_rect(left, top, 3, bh, 0.95, 0.18, 0.22, 1)
        ui.draw_text(left + 13, top + 5, label, 1, 1, 1, 1)
        ui.draw_line(cx - 9, cy - 11, cx, cy - 2, 0.95, 0.18, 0.22, 1, 3)
        ui.draw_line(cx, cy - 2, cx + 9, cy - 11, 0.95, 0.18, 0.22, 1, 3)
    end
    if noticeLeft > 0 then vise.ui.draw_text(40, 40, notice, 1, 0.85, 0.2, 1) end
end)
local function tapped(key)
    local ok, down = pcall(vise.input.just_pressed, key)
    return ok and down
end

local missing = {}
local function need(name)
    local ok, lib = pcall(require, name)
    if ok then return lib end
    table.insert(missing, name)
    vise.log("hitman: require " .. name .. " failed: " .. tostring(lib))
    return nil
end
local PhoneComms = need("phone_comms")   -- ticks itself; don't call PhoneComms.tick
local NpcDirector = need("npc_director")
local GameUI = need("game_ui")
if #missing > 0 then
    show("can't start, failed to load from scripts/lib: " .. table.concat(missing, ", "), math.huge)
    return
end

local RED, STYLE, RADIUS = 0x333FC632, 0x85C4987B, 80.0

local OBJECTIVE, ROUTE_COLOUR, GPS_SLOT = 0x1857A152, 0x0490DEB3, 1
-- the game only lets words be changed on labels it already has, so two rarely seen prompts are borrowed
local ZONE_LABEL, TARGET_LABEL = vise.joaat("INTERACT_DEFUSE"), vise.joaat("INTERACT_SELL")

local cast = NpcDirector.Director.new()
local job, contact = nil, nil
local removing = {}
local nextOffer, active = 60, false
local PLACES = {
    { name = "247 - Bayside", x = -420, y = 1621, z = 4.7 },
    { name = "247 - Belville", x = -1798, y = 2702, z = 19.4 },
    { name = "247 - Downtown", x = -897, y = 106, z = 12.8 },
    { name = "247 - Emerald Springs", x = -3374, y = -3374, z = 13.4 },
    { name = "247 - Key Lento", x = -2000, y = -5353, z = 8.9 },
    { name = "247 - Millport", x = -1426, y = 6359, z = 98.9 },
    { name = "247 - Ocean Beach", x = 1801, y = 311, z = 4.6 },
    { name = "247 - Waning Sands", x = -305, y = 4237, z = 6.2 },
    { name = "247 - Washington Beach", x = 937, y = 2906, z = 6.6 },
    { name = "247 - West Vice-Dale County", x = -4487, y = 224, z = 11.4 },
    { name = "A Better You", x = -1236, y = 2896, z = 11.4 },
    { name = "A&L Surf Mart", x = 1945, y = 1315, z = 4.3 },
    { name = "Aline's Thrift Store", x = -1019, y = 1429, z = 4.6 },
    { name = "Alpha Convenience Store - Gellhorn", x = -5282, y = 3577, z = 64.9 },
    { name = "Au Courant", x = -1204, y = -1750, z = 4.0 },
    { name = "Bargain World", x = -6366, y = 2774, z = 11.4 },
    { name = "Barnacle Beauties", x = -3205, y = -6681, z = 7.7 },
    { name = "Barrage Gun Supply", x = -6423, y = -6346, z = 2.8 },
    { name = "Basic Beach - Ocean Beach", x = -307, y = 45, z = 3.4 },
    { name = "Bellissima Hair Salon", x = -2811, y = 756, z = 3.7 },
    { name = "Biff's Gun Supply", x = -3298, y = 4243, z = 32.3 },
    { name = "Big Shots", x = -2324, y = -3397, z = 10.1 },
    { name = "Black Eagle", x = -2578, y = 1372, z = 9.4 },
    { name = "Blessed Food Market", x = -1100, y = 1204, z = 6.2 },
    { name = "Bunch Farms Country Store", x = -4850, y = -3374, z = 4.1 },
    { name = "Captain Starlings Barber Shop", x = -2777, y = 4335, z = 24.0 },
    { name = "Chuck's Tackle & Shot", x = -2143, y = -5533, z = 5.9 },
    { name = "Clip & Fade", x = -300, y = 1808, z = 8.8 },
    { name = "Crosstown Cutz", x = -628, y = 1191, z = 18.1 },
    { name = "Delgado & Sons", x = -1835, y = 374, z = 4.1 },
    { name = "El Jardin", x = -265, y = -528, z = 22.5 },
    { name = "Emerald Springs Country Store", x = -3993, y = 2124, z = 5.9 },
    { name = "Emilio's Auto Center Food Store", x = -1098, y = 731, z = 5.4 },
    { name = "Flip Flop House", x = -2427, y = -5886, z = 7.9 },
    { name = "Gabriel Wexler", x = 1846, y = 600, z = 3.9 },
    { name = "Gellhorn Outfitters", x = -6747, y = 4041, z = 3.8 },
    { name = "Globe Oil Food Center - Crosstown", x = -765, y = 660, z = 3.5 },
    { name = "Hair By Clair", x = -6934, y = 182, z = 16.5 },
    { name = "Hamlet Thrift", x = -2613, y = -3592, z = 9.8 },
    { name = "Hamlet Traders", x = -2574, y = -3051, z = 11.9 },
    { name = "Huck's Pump N Go", x = -5756, y = 6617, z = 15.2 },
    { name = "Hugo's Quick-Mart", x = -889, y = 888, z = 4.1 },
    { name = "Jagua Club Lounge", x = 1963, y = -317, z = 128.0 },
    { name = "La Vaca Sabrosa", x = -1211, y = 27, z = 1.0 },
    { name = "Leonida Key Lento Mini Mart", x = -2805, y = -6301, z = 5.1 },
    { name = "LTD Food Mart - Ocean Beach", x = 1800, y = 43, z = 4.2 },
    { name = "Maximo Grill", x = -2553, y = -3368, z = 9.3 },
    { name = "MID - Ocean Beach", x = 1627, y = 224, z = 15.0 },
    { name = "MID - Waning Sands", x = -154, y = 4028, z = 5.6 },
    { name = "Nifty Threads Island Wear", x = -2683, y = -6112, z = 5.6 },
    { name = "Onyx Salon", x = -165, y = 2184, z = 6.5 },
    { name = "Oomph!", x = 1899, y = 1620, z = 5.5 },
    { name = "Pawn & Gun - Port Gellhorn", x = -6347, y = 3365, z = 6.7 },
    { name = "Phil's Ammu-Nation", x = -1793, y = -2463, z = 5.8 },
    { name = "Port Gellhorn Yard Sale", x = -6529, y = 2959, z = 4.8 },
    { name = "Prestige Firearms", x = 1675, y = 1370, z = 4.3 },
    { name = "Quick Picks Mini Mart", x = -794, y = -278, z = 3.9 },
    { name = "Redshaw's General Store", x = -3152, y = 6972, z = 139.1 },
    { name = "Richardson Hunting Supplies", x = -5566, y = -1448, z = 41.3 },
    { name = "Rico's Convenience Store", x = -1283, y = 803, z = 6.5 },
    { name = "RON Stop'N'Snack - Balsero", x = -2068, y = 1145, z = 7.0 },
    { name = "RON Stop'N'Snack - Little Cuba", x = -1053, y = 212, z = 3.0 },
    { name = "RON Stop'N'Snack - Salton", x = -1980, y = 177, z = 3.4 },
    { name = "RON Stop'N'Snack - Southside", x = -1707, y = -1772, z = 6.5 },
    { name = "RON Stop'N'Snack - Washington Beach", x = 1648, y = 1730, z = 3.9 },
    { name = "Sarena's Bargain Store", x = -6536, y = 3609, z = 5.8 },
    { name = "Señorita Co.", x = -579, y = -236, z = 3.4 },
    { name = "Shiners Leonida - Waning Sands", x = -322, y = 3960, z = 6.6 },
    { name = "Shiners Leonida - Waxman Island", x = 275, y = 512, z = 4.3 },
    { name = "Slinger - Decor District", x = -345, y = 2098, z = 4.8 },
    { name = "Slinger - Tequesta", x = -892, y = -1033, z = 7.7 },
    { name = "Suburban", x = -548, y = -45, z = 5.8 },
    { name = "Tactical Outlet Guns", x = -2018, y = 2820, z = 22.3 },
    { name = "Tequesta Guns & Ammo", x = -1179, y = -1195, z = 3.9 },
    { name = "The Rusty Anchor", x = -2256, y = -5268, z = 4.0 },
    { name = "The Thirsty Wolf", x = -2023, y = 3900, z = 34.8 },
    { name = "This / That - Ocean Beach", x = 1703, y = -145, z = 3.6 },
    { name = "Thrillbilly Mud Club Drinks Tent", x = -3776, y = 4914, z = 19.0 },
    { name = "Trotman's Supermarket", x = -1125, y = 6471, z = 31.7 },
    { name = "Tucker's Citrus Farms", x = -3764, y = 2955, z = 30.2 },
    { name = "Vice City Firearms", x = -1365, y = -597, z = 4.3 },
    { name = "Woodhatch", x = -6762, y = -96, z = 8.6 },
    { name = "Xero Food Mart - Belville", x = -1424, y = 2523, z = 16.3 },
    { name = "Xero Food Mart - Buckskin Swamp", x = -3634, y = 751, z = 2.9 },
    { name = "Xero Food Mart - Grassrivers", x = -6228, y = -779, z = 7.7 },
    { name = "Xero Food Mart - Grassrivers", x = -4098, y = -2360, z = 27.4 },
    { name = "Xero Food Mart - La Perle", x = -622, y = 1918, z = 3.9 },
    { name = "Xero Food Mart - Rockridge", x = -1289, y = 996, z = 4.5 },
    { name = "Xero Food Mart - Salton", x = -1572, y = -88, z = 3.3 },
    { name = "Xero Food Mart - South Kelly County", x = -5332, y = 1098, z = 57.5 },
    { name = "Xero Food Mart - Southside", x = -1674, y = -2187, z = 5.1 },
    { name = "Xero Food Mart - Tequesta", x = -1109, y = -888, z = 2.7 },
    { name = "Xero Food Mart - Waning Sands", x = 159, y = 4041, z = 3.6 },
    { name = "Avery Pawn", x = -6373, y = 3845, z = 18.4 },
    { name = "Casa de Empeño", x = 1770, y = 1021, z = 4.6 },
    { name = "Pawn Stash", x = -629, y = 1657, z = 5.6 },
    { name = "Druthers State Bank", x = -1393, y = 2803, z = 19.6 },
    { name = "Fleeca - VCIA", x = -1726, y = -487, z = 4.7 },
    { name = "Lombank - Ocean Beach", x = 1410, y = 354, z = 3.7 },
    { name = "Payday Loans Store - Little Cuba", x = -1298, y = 442, z = 14.5 },
    { name = "ShoreFront - Watson Bay", x = -5055, y = -3273, z = 5.0 },
    { name = "Sinfrontera National Bank", x = -940, y = -1249, z = 5.0 },
    { name = "247 - Hamlet", x = -2223, y = -3188, z = 10.9 },
    { name = "A-Roamer Wild Coffee", x = -6593, y = 289, z = 9.1 },
    { name = "A-Roamer Wild Coffee", x = -2794, y = 6756, z = 118.7 },
    { name = "Adventure Golf Desk Deli", x = -3877, y = 705, z = 5.7 },
    { name = "Aficiona Dough", x = 21, y = 165, z = 2.9 },
    { name = "Akio Hotel Poolside Bar", x = -387, y = -1254, z = 5.8 },
    { name = "Albany Hotel Outdoor Bar", x = 2009, y = 1785, z = 8.3 },
    { name = "Albany Hotel Poolside Bar", x = 1641, y = 2382, z = 4.5 },
    { name = "Alderney Joe's - Bayside", x = -418, y = 866, z = 2.9 },
    { name = "Alpha Convenience Store - Belville", x = -798, y = 2942, z = 7.6 },
    { name = "Ambrosia Raceway Park Bar", x = -2966, y = 4636, z = 25.4 },
    { name = "Anakala Sam's", x = -2462, y = 4174, z = 23.9 },
    { name = "Annabelle Hotel Champagne Bar", x = -778, y = 475, z = 4.4 },
    { name = "Arcadian Bar", x = -642, y = 142, z = 26.8 },
    { name = "Aurum Condos Champagne Bar", x = -658, y = -822, z = 4.6 },
    { name = "Beach Club Cafe", x = 1669, y = -1651, z = 3.9 },
    { name = "Beach Rose Apartments Poolside Bar", x = 1163, y = 998, z = 6.1 },
    { name = "Better Bread", x = -6409, y = 367, z = 8.1 },
    { name = "Bimyou", x = -775, y = -573, z = 3.1 },
    { name = "Black Bear Cafe", x = -4098, y = 2808, z = 10.3 },
    { name = "Boiled Peanuts Stand", x = -4892, y = 6649, z = 103.7 },
    { name = "Boiled Peanuts Stand", x = -4833, y = 1894, z = 12.3 },
    { name = "Boiled Peanuts Stand", x = -2959, y = -3255, z = 9.9 },
    { name = "Boiled Peanuts Stand", x = -2774, y = 7325, z = 71.0 },
    { name = "Brandy Carmine Hotel Bar", x = 1577, y = 2597, z = 3.3 },
    { name = "Brodies Snack Bar - Catalan Key", x = 44, y = -1659, z = 7.1 },
    { name = "Buck Creek Country Store", x = -6865, y = 544, z = 2.0 },
    { name = "Calique Rooftop Bar", x = 1907, y = 815, z = 15.5 },
    { name = "Capri Country Club Champagne Bar", x = -7239, y = 155, z = 5.9 },
    { name = "Chacey's - Downtown", x = -274, y = 282, z = 6.7 },
    { name = "Chacey's - Salton", x = -2320, y = 159, z = 4.3 },
    { name = "Chicky's Tiki Bar", x = -6322, y = -6534, z = 2.8 },
    { name = "Chihuahua Hotdogs - Balsero", x = -4774, y = 4433, z = 14.9 },
    { name = "Chihuahua Hotdogs - Downtown", x = -361, y = -154, z = 2.6 },
    { name = "Chihuahua Hotdogs - Emerald Springs", x = -4194, y = 2653, z = 7.7 },
    { name = "Chihuahua Hotdogs - Grassrivers", x = -3553, y = -2989, z = 1.9 },
    { name = "Chihuahua Hotdogs - Key Lento", x = -2179, y = -5749, z = 4.9 },
    { name = "Chihuahua Hotdogs - Salton", x = -1423, y = -1456, z = 2.8 },
    { name = "Chihuahua Hotdogs - Southside", x = -1604, y = -1948, z = 4.0 },
    { name = "Cody's Famous Fresh Road Grill - Ambrosia", x = -2320, y = 3797, z = 26.0 },
    { name = "Cody's Famous Fresh Road Grill - Gellhorn", x = -7389, y = 2202, z = 5.0 },
    { name = "Crop Circles Donuts & Coffee", x = -5918, y = 0, z = 5.5 },
    { name = "Dicken Buns", x = -5709, y = 4238, z = 24.6 },
    { name = "Discount Liquors", x = -1988, y = -2161, z = 5.8 },
    { name = "Doigt d'Or Champagne Bar", x = 2083, y = 1121, z = 6.1 },
    { name = "Drive-Thru Speaker", x = -4240, y = 7197, z = 65.6 },
    { name = "Drive-Thru Speaker", x = -2770, y = 4130, z = 24.0 },
    { name = "Drive-Thru Speaker", x = -1, y = 4218, z = 4.8 },
    { name = "Déjà Brew Coffee", x = -2651, y = -4659, z = 2.6 },
    { name = "Déjà Brew Coffee", x = -270, y = 1108, z = 3.3 },
    { name = "Effluvia", x = 1470, y = 1339, z = 43.2 },
    { name = "Ferruccio Tucci - Capri", x = -6934, y = 369, z = 12.1 },
    { name = "Fin & Farm Bar", x = 1794, y = -490, z = 3.0 },
    { name = "Fresh Mexican Food", x = -2835, y = 564, z = 3.9 },
    { name = "Full Plate Brasserie Bar", x = -1092, y = -1382, z = 3.7 },
    { name = "Future Leonida Art Museum Bar", x = -162, y = 618, z = 2.9 },
    { name = "Galina Ballet Opera House Deli", x = -498, y = 688, z = 3.6 },
    { name = "Globe Oil Food Center - Hamlet", x = -2823, y = -3421, z = 4.5 },
    { name = "Hank's Waffles", x = -6190, y = 4528, z = 15.5 },
    { name = "Haymarket Champagne Bar", x = 1268, y = 594, z = 95.8 },
    { name = "High Tide Hotel Restaurant", x = -1154, y = -1995, z = 88.7 },
    { name = "Hollow Earth Stall", x = -4766, y = 2481, z = 17.2 },
    { name = "Home Bar", x = -3146, y = 4048, z = 26.3 },
    { name = "Home Grown Produce", x = -1932, y = 7134, z = 32.8 },
    { name = "Ice Cream Cafe", x = -340, y = 3750, z = 9.1 },
    { name = "Juice Hut - Ocean Beach", x = 2134, y = -35, z = 2.9 },
    { name = "Kowaachobee Cafe & Bar", x = -4135, y = 1009, z = 4.8 },
    { name = "La Parrilla Cubana", x = -1561, y = 4380, z = 25.8 },
    { name = "La Sombrilla - Ocean Beach", x = 2124, y = 316, z = 7.8 },
    { name = "La Villette Poolside Bar", x = 1948, y = 2025, z = 2.2 },
    { name = "Leaf Links Champagne Bar", x = 754, y = 2343, z = 8.2 },
    { name = "Lennie's Diner", x = -5174, y = 6900, z = 39.0 },
    { name = "Leonida Truck Stop", x = -3272, y = -2961, z = 8.8 },
    { name = "Liquor Store", x = -1300, y = -403, z = 4.1 },
    { name = "Mamma Cita's Cafe - Downtown", x = -529, y = -448, z = 4.5 },
    { name = "Marbles - Ambrosia", x = -3087, y = 4308, z = 25.6 },
    { name = "Marbles - Salton", x = -1281, y = -808, z = 4.4 },
    { name = "Mojito Mae's", x = 421, y = -1959, z = 5.6 },
    { name = "Monezza Heights Deck Bar", x = -184, y = -1221, z = 17.0 },
    { name = "Nate's Bar", x = -4989, y = -3596, z = 3.1 },
    { name = "Neo Paloma Rooftop Bar", x = -893, y = -797, z = 23.3 },
    { name = "One Stop Liquor - Key Lento", x = -3083, y = -6527, z = 5.2 },
    { name = "Paradise RV Park Bar", x = -4092, y = -3088, z = 6.2 },
    { name = "Paradise Wines Vineyard Bar", x = -3351, y = 5342, z = 45.0 },
    { name = "Park N Glow", x = -1778, y = -82, z = 3.2 },
    { name = "Peewees - Downtown", x = -161, y = -67, z = 4.4 },
    { name = "Plantfaced Vegan Burgers", x = 1497, y = 856, z = 4.9 },
    { name = "Produce Stall", x = -5823, y = 5279, z = 68.5 },
    { name = "Queen's Cream", x = -5224, y = -3453, z = 5.0 },
    { name = "RON Car Wash - Bayside", x = -56, y = 1934, z = 3.1 },
    { name = "Rustler's Grill", x = -3327, y = 2910, z = 9.9 },
    { name = "Scoop Daddy", x = 1168, y = -1505, z = 1.6 },
    { name = "Sipster", x = -332, y = 2316, z = 3.1 },
    { name = "Skeeter's", x = -2604, y = -3890, z = 2.7 },
    { name = "Tequesta East Bar", x = -832, y = -1424, z = 5.9 },
    { name = "Tequesta Tides Champagne Bar", x = -427, y = -838, z = 43.5 },
    { name = "The Best Burgers", x = -4282, y = -336, z = 12.1 },
    { name = "The Cheeky Mutineer", x = -2530, y = -5716, z = 3.1 },
    { name = "The Chomp Stop", x = -3292, y = 1457, z = 5.3 },
    { name = "The Pier Hotel Poolside Bar", x = -7116, y = 6, z = 6.7 },
    { name = "The Savannah Restaurant & Bar", x = 466, y = 213, z = 2.7 },
    { name = "The Steel Drop", x = -1884, y = 7996, z = 2.9 },
    { name = "Thrillbilly Mud Club BBQ Tent", x = -4092, y = 4711, z = 32.6 },
    { name = "Tipsy Palms Beach Bar", x = 586, y = -2105, z = 4.0 },
    { name = "Uncle Jack's Liquor - Bayside", x = -399, y = 1262, z = 3.8 },
    { name = "Vice Rowing Club Bar", x = 707, y = -1790, z = 7.4 },
    { name = "Wildland Zoo Beach Bar", x = 106, y = 583, z = 3.1 },
    { name = "Xero Food Mart - Capri", x = -6536, y = -184, z = 8.4 },
    { name = "Aural Expert", x = 1576, y = 512, z = 3.5 },
    { name = "Best Priced Electrical Supplies", x = -938, y = 1647, z = 13.9 },
    { name = "Florence & Co.", x = -2792, y = 4568, z = 23.6 },
    { name = "247 - West Kalaga", x = -4039, y = 7183, z = 65.6 },
    { name = "Arrow Gas - VCIA", x = -1592, y = -666, z = 2.9 },
    { name = "Electric Vehicle Charger", x = -6738, y = 182, z = 11.2 },
    { name = "Electric Vehicle Charger", x = -6640, y = 2650, z = 14.9 },
    { name = "Electric Vehicle Charger", x = -6396, y = 2587, z = 17.4 },
    { name = "Electric Vehicle Charger", x = -6245, y = 3041, z = 6.9 },
    { name = "Electric Vehicle Charger", x = -5207, y = -7290, z = 2.7 },
    { name = "Electric Vehicle Charger", x = -4917, y = 1673, z = 24.4 },
    { name = "Electric Vehicle Charger", x = -3819, y = -2577, z = 15.8 },
    { name = "Electric Vehicle Charger", x = -3596, y = -2813, z = 5.7 },
    { name = "Electric Vehicle Charger", x = -2802, y = 8061, z = 5.8 },
    { name = "Electric Vehicle Charger", x = -2699, y = -31, z = 5.1 },
    { name = "Electric Vehicle Charger", x = -2627, y = 6070, z = 89.2 },
    { name = "Electric Vehicle Charger", x = -2296, y = 395, z = 3.6 },
    { name = "Electric Vehicle Charger", x = -2209, y = -831, z = 8.9 },
    { name = "Electric Vehicle Charger", x = -2084, y = 7328, z = 40.8 },
    { name = "Electric Vehicle Charger", x = -1877, y = -3564, z = 5.8 },
    { name = "Electric Vehicle Charger", x = -1703, y = -875, z = 3.4 },
    { name = "Electric Vehicle Charger", x = -1087, y = 5323, z = 36.1 },
    { name = "Electric Vehicle Charger", x = -781, y = 6221, z = 20.5 },
    { name = "Electric Vehicle Charger", x = -773, y = 2713, z = 8.7 },
    { name = "Electric Vehicle Charger", x = -651, y = 3197, z = 9.1 },
    { name = "Electric Vehicle Charger", x = -580, y = 4929, z = 24.9 },
    { name = "Electric Vehicle Charger", x = -572, y = 1415, z = 3.9 },
    { name = "Electric Vehicle Charger", x = -249, y = -939, z = 12.9 },
    { name = "Electric Vehicle Charger", x = -189, y = -1941, z = 4.7 },
    { name = "Electric Vehicle Charger", x = -76, y = -1795, z = 4.9 },
    { name = "Electric Vehicle Charger", x = -73, y = -1025, z = 4.9 },
    { name = "Electric Vehicle Charger", x = 18, y = 1155, z = 2.7 },
    { name = "Electric Vehicle Charger", x = 207, y = -470, z = 5.2 },
    { name = "Electric Vehicle Charger", x = 304, y = 3552, z = 2.5 },
    { name = "Electric Vehicle Charger", x = 689, y = -546, z = 5.1 },
    { name = "Electric Vehicle Charger", x = 1260, y = 2118, z = 2.8 },
    { name = "Electric Vehicle Charger", x = 1717, y = -1189, z = 5.4 },
    { name = "Electric Vehicle Charger", x = 1867, y = -1564, z = 5.1 },
}


local function look(model, desc) return { model = model .. "_00", desc = desc } end
local LOOKS = {
    look("a_m_y_aa_basketball_sport_mixed_mid", "Male, young adult. Wearing basketball clothes."),
    look("a_m_y_aa_skatewear_casual_mixed_mid", "Male, young adult. Wearing skater clothes."),
    look("a_m_o_aa_golfer_sport_mixed_mid", "Male, older. Wearing golf clothes."),
    look("a_m_x_aa_hiker_casual_mixed_mid", "Male. Wearing hiking gear."),
    look("a_m_x_aa_motorcycleclassic_casual_mixed_mid", "Male. Wearing classic biker clothes."),
    look("a_m_x_aa_genpopfishing_casual_mixed_mid", "Male. Wearing fishing clothes."),
    look("a_m_x_aa_vagrant_mixed_mixed_low", "Male. Wearing ragged, worn-out clothes."),
    look("a_f_y_aa_basketball_sport_mixed_mid", "Female, young adult. Wearing basketball clothes."),
    look("a_f_y_aa_skatewear_casual_mixed_mid", "Female, young adult. Wearing skater clothes."),
    look("a_f_o_aa_golfer_sport_mixed_mid", "Female, older. Wearing golf clothes."),
    look("a_f_x_aa_yoga_sport_mixed_mid", "Female. Wearing yoga clothes."),
    look("a_f_x_aa_hiker_casual_mixed_mid", "Female. Wearing hiking gear."),
}

local function native(name, sig, ...)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        vise.log("hitman: " .. name .. ": " .. tostring(a))
        return nil
    end
    return a, b, c
end

local function playerPed() return native("PLAYER::PLAYER_PED_ID", "->h") end
local function coords(e) return native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true) end
local function exists(e) return native("ENTITY::DOES_ENTITY_EXIST", "h->b", e) == true end
local function dead(e) return native("ENTITY::IS_ENTITY_DEAD", "h->b", e) == true end

-- career record, kept between sessions
local stats = { rep = 0, done = 0, clean = 0, failed = 0, bonuses = 0, earned = 0 }
for key in stats do
    local ok, v = pcall(vise.storage.get, "hitman_" .. key)
    if ok and tonumber(v) then stats[key] = tonumber(v) end
end
local function record(changes)
    for key, n in changes do
        stats[key] = math.max(0, stats[key] + n)
        local ok, err = pcall(vise.storage.set, "hitman_" .. key, stats[key])
        if not ok then vise.log("hitman: could not save " .. key .. ": " .. tostring(err)) end
    end
end

local RANKS = { { 0, "Recruit" }, { 12, "Contractor" }, { 30, "Professional" }, { 60, "Cleaner" }, { 100, "Silent Assassin" } }
local function rank()
    local n = 1
    for i, r in RANKS do
        if stats.rep >= r[1] then n = i end
    end
    return n
end

-- who is texting: same number, different people.
-- raise / pull are the odds when you haggle; the rest of the time they just say no
-- Marlowe writes like a gentleman, Ghost in terse lowercase, Dutch shouts
local CLIENTS = {
    {   name = "Marlowe", pay = 1.0, quiet = 0.5, police = 0.6,
        raise = 0.6, pull = 0.05, bump = { 10, 20 },
        open = "Marlowe. Agent 67, a delicate matter.", vipOpen = "Marlowe. Agent 67, a guarded affair.",
        fee = "Fee $%d. Near %s, %s.", guards = "Guards: %d, $%d each.", moving = "The subject walks.",
        terms = { quiet = "Silence, please.", police = "No constabulary." },
        knife = "A blade, up close, earns $%d more.", long = "From 60 m or more earns $%d more.", ask = "Shall we?",
        brief = "Observe from a distance. Be certain before you act.",
        onsite = "Your subject is present. Patience now.", walking = "The subject is strolling. I've marked them. Follow discreetly.",
        id = "Yes, that's the one. Proceed.", photo = "That is your subject.",
        down = "I see. Allow me a moment to verify.",
        yes = "Very well. I can stretch to $%d. Agreed?", no = "I'm afraid it remains $%d. Agreed?",
        pulled = "A pity. I'll place this one elsewhere.", declined = "Understood. Another time.",
        clean = "Beautifully done, Agent 67. $%d is in your BuckMe.", sloppy = "I expected better: %s. $%d, less the penalty.",
        bonus = "Your $%d bonus is included.", muscle = "And $%d for the guards.",
        ambush = "I've been deceived. It's a trap! Leave, or finish them.", stand = "Quite a mess. One moment.",
        trap = "That was not my doing. $%d for your trouble.", escaped = "Glad you're away. No fee, I'm afraid.",
        died = "I hear it went badly. Recover, my friend.", slow = "I couldn't wait. Another time.",
        wrong = "That was a civilian. Our arrangement is void.", slipped = "The subject has gone. We'll let it rest.",
        noshow = "They never arrived. My apologies.",
        indoor = "Your subject is indoors. We have followed them for %d hours and placed a tracker on them. It will guide you.",
        tracked = "We have followed your subject for %d hours and placed a tracker on them. They are just outside.",
        drive = "The subject has taken a motorcar. Do keep up. Bound for %s." },
    {   name = "Ghost", pay = 1.15, quiet = 0.7, police = 1.0,
        raise = 0.35, pull = 0.25, bump = { 10, 20 },
        open = "ghost. 67, got one.", vipOpen = "ghost. 67, big one. careful.",
        fee = "$%d. %s. %s.", guards = "%d guards. $%d each.", moving = "they move.",
        terms = { quiet = "no noise.", police = "no cops. ever." },
        knife = "blade, close: +$%d.", long = "60 m or more: +$%d.", ask = "in or out?",
        brief = "stay far. be sure. trust nobody near them.",
        onsite = "they're there. don't rush.", walking = "they're moving. marked. don't get seen.",
        id = "that's them. go.", photo = "that's them.",
        down = "wait. checking.",
        yes = "fine. $%d. keep it quiet. yes?", no = "no. more money leaves a trail. $%d. yes?",
        pulled = "why so greedy? who sent you? done.", declined = "forget you saw this.",
        clean = "nobody saw. good, 67. $%d sent.", sloppy = "messy: %s. $%d. i took my cut.",
        bonus = "bonus $%d in there.", muscle = "guards: $%d.",
        ambush = "trap. not me. get out or drop them.", stand = "all down? hold.",
        trap = "not my setup. $%d. burn this.", escaped = "you're clear. no pay. go dark.",
        died = "heard. stay down a while.", slow = "too slow. gone.",
        wrong = "wrong one. civilian. we're done.", slipped = "lost them. dropped.",
        noshow = "no show. abort.",
        indoor = "they're inside. tailed them %d hours. tracker planted. follow it.",
        tracked = "tailed them %d hours. tracker planted. they're outside.",
        drive = "they're in a car. keep back. heading to %s." },
    {   name = "Dutch", pay = 1.1, quiet = 0, police = 0.3,
        raise = 0.45, pull = 0.35, bump = { 25, 40 },
        open = "DUTCH here, 67! Got a live one.", vipOpen = "DUTCH here, 67! BIG fish!",
        fee = "$%d, down by %s, %s.", guards = "%d goons, $%d a head.", moving = "They're hoofin' it.",
        terms = { police = "Keep the cops off it!" },
        knife = "Stick 'em with a knife: $%d extra!", long = "Pop 'em from 60 m: $%d extra!", ask = "You in?",
        brief = "Eyeball 'em from way back, make sure, then drop 'em!",
        onsite = "Your chump's there! Don't blow it.", walking = "They're on the move! Marked 'em. Get after it!",
        id = "That's the bum! Do it!", photo = "There's your ugly mug!",
        down = "Ooh, they dropped! Lemme check.",
        yes = "Ha! You got nerve. $%d. Deal?", no = "Don't push it. $%d. Deal?",
        pulled = "You shakin' ME down? Get lost!", declined = "Your loss, pal!",
        clean = "NOW that's how it's done, 67! $%d, all yours!", sloppy = "What was THAT? %s! $%d, and be grateful.",
        bonus = "Threw in your $%d bonus!", muscle = "Plus $%d for the goons!",
        ambush = "IT'S A SETUP! Light 'em up or RUN!", stand = "You smoked 'em ALL? Hang on.",
        trap = "Wasn't me, swear it! Here's $%d.", escaped = "Ya made it! No cash though, kid.",
        died = "Heard you ate dirt. Walk it off!", slow = "Too slow, pal! Gave it away.",
        wrong = "WRONG GUY! That's a civvy! Deal's off!", slipped = "They slipped ya! Forget it.",
        noshow = "Chump never showed. Bah!",
        indoor = "Your chump's INSIDE! Been on 'em %d hours. Slipped a tracker on 'em, follow the ping!",
        tracked = "Been on your chump %d hours! Tracker's on 'em. They popped outside!",
        drive = "They grabbed some wheels! Floor it, they're off to %s!" },
}
local AMBUSH_CHANCE = 1 / 6
local lastAmbush = false

-- only an open offer has choices
local function replies()
    if job and job.state == "offer" then
        local list = { { id = "accept", label = "Accept" }, { id = "decline", label = "Decline" } }
        if not job.haggled then table.insert(list, { id = "haggle", label = "Ask for more" }) end
        return list
    end
    if job and job.state == "live" and not job.alarm then
        return { { id = "photo", label = if job.photoPaid then "Show me again" else "Send a photo ($200)" } }
    end
    return {}
end


-- messages arrive like someone is typing them, never in a clump
local clock, lastDue = 0, 0
-- VISE's Messages view holds 16 bubbles; past that it repeats messages. Empty the
-- thread between jobs before it fills. Each clear uses up one of VISE's 16 thread
-- slots until the game restarts, so stop after a dozen.
local inThread, threadClears = 0, 0
local function tidyThread()
    if inThread < 9 or threadClears >= 12 or not (contact and contact.native_id) then return end
    local ok, cleared = pcall(vise.native.call, "VISE::_SMS_CLEAR_THREAD", "u32->b", contact.native_id)
    vise.log("hitman: thread cleared: " .. tostring(ok and cleared))
    if ok and cleared then inThread, threadClears = 0, threadClears + 1 end
end

local function say(text, urgent)
    vise.log("hitman: client: " .. text)
    if contact then
        local due = clock + 0.4
        if not urgent then
            local typing = 1.5 + math.min(#text / 60, 2.5) + math.random() * 1.5
            due = math.max(clock + typing, lastDue + 3)
        end
        lastDue = math.max(lastDue, due)
        local ok, err = contact:send_text(text, { replies = replies(), delay_ms = math.floor((due - clock) * 1000),
            -- while the popup is up, opening the phone goes straight to this thread;
            -- keep it short so one message is gone before the next arrives
            seconds = if job and job.state == "offer" then 15 else 8 })
        inThread += 1
        if not ok then show("text failed: " .. tostring(err)) end
    end
end

-- without its own name the game calls the blip "Destination"
local function nameBlip(blip, label, name)
    local set = native("VISE::_SET_TEXT_LABEL", "u32,buf->b", label, buffer.fromstring(name .. "\0"))
    vise.log("hitman: label for " .. name .. " set: " .. tostring(set))
    if set ~= true then return false end
    native("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", blip, label)
    return true
end

-- if the borrowed label is refused, try the library's own blip text
local function namedBlip(opts, label, name)
    local blip, why = GameUI.blip(opts)
    if not blip or nameBlip(blip, label, name) then return blip, why end
    opts.text = name
    local ok, other = pcall(GameUI.blip, opts)
    if ok and other then
        GameUI.remove_blip(blip)
        return other
    end
    return blip
end

-- a map ping stuck to the target, so it moves when they do
local function pingTarget()
    if job.marker then return end
    local blip, why = namedBlip({ entity = job.ped, style = OBJECTIVE, color = RED }, TARGET_LABEL, "Target")
    if not blip then blip, why = namedBlip({ entity = job.ped, color = RED }, TARGET_LABEL, "Target") end
    job.marker = blip
    if blip then
        vise.log("hitman: target ping added")
    else
        vise.log("hitman: target ping: " .. tostring(why))
    end
end

local function stopRoute()
    if job and job.routed then
        native("PATH::_STOP_ROUTE_IN_GPS_SLOT", "i32->", GPS_SLOT)
        job.routed = false
    end
end

-- surveillance camera: a few seconds looking at the target up close
local PHOTO_FEE, PHOTO_TIME = 200, 3.5
local photo = nil

-- "studio" shot: lift the target into open sky for the photo, then put them back exactly
local STUDIO_HEIGHT = 45
local function placeAt(ped, x, y, z)
    native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
end

local function leaveStudio(from)
    if not from or not exists(from.ped) then return end
    placeAt(from.ped, from.x, from.y, from.z)
    native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", from.ped, false)
    native("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", from.ped, false)
end

local function enterStudio(ped)
    local x, y, z = coords(ped)
    if not x then return nil end
    native("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    native("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
    placeAt(ped, x, y, z + STUDIO_HEIGHT)
    return { ped = ped, x = x, y = y, z = z }
end

local function closePhoto()
    if not photo then return end
    leaveStudio(photo.from)
    native("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    native("CAMERA::SET_CAM_ACTIVE", "i32,b->", photo.cam, false)
    native("CAMERA::DESTROY_CAM", "i32,b->", photo.cam, false)
    photo = nil
end

-- where the camera goes: in front of the target, looking back at their chest
local function photoView()
    local x, y, z = coords(job.ped)
    local fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", job.ped)
    if not x or not fx then return nil end
    local far, up = 2.6, 0.45
    local cx, cy, cz = x + fx * far, y + fy * far, z + up
    local pitch = math.atan2((z + 0.15) - cz, far)
    local yaw = math.atan2(fx, -fy)
    return cx, cy, cz, pitch, yaw
end

local function takePhoto()
    if photo then return end
    if not job or job.state ~= "live" or not exists(job.ped) or dead(job.ped) then
        show("no target to photograph yet.", 6)
        return
    end
    if native("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", job.ped, false) == true then
        show("can't get a clear shot of them in a car. Try again when they're out.", 6)
        return
    end
    local me = playerPed()
    if job.alarm or native("PED::IS_PED_SHOOTING", "h->b", me) == true
        or native("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) == true then
        show("not now. Get out of the car or out of the fight first.", 6)
        return
    end
    local from = enterStudio(job.ped)
    if not from then return end
    local cx, cy, cz, pitch, yaw = photoView()
    if not cx then leaveStudio(from); return end
    local cam = native("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
        vise.joaat("DEFAULT_SCRIPTED_CAMERA"), cx, cy, cz, pitch, 0.0, yaw, 38.0, true, 2)
    if not cam or cam == 0 then
        leaveStudio(from)
        show("the camera didn't work.", 6)
        return
    end
    native("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
    native("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    photo = { cam = cam, left = PHOTO_TIME, from = from }
    vise.log("hitman: photo camera " .. tostring(cam) .. " on")
    job.photoPaid = true   -- charged once per contract, taken off the fee
end

local function updatePhoto(dt)
    if not photo then return end
    photo.left -= dt
    if photo.left <= 0 or not job or job.state ~= "live" or job.alarm or not exists(job.ped)
        or dead(playerPed()) then
        closePhoto()
        if job and job.state == "live" and not job.alarm then say(job.client.photo) end
        return
    end
    local cx, cy, cz, pitch, yaw = photoView()
    if not cx then return end
    native("CAMERA::SET_CAM_COORD", "i32,v3,b->", photo.cam, cx, cy, cz, false)
    native("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", photo.cam, pitch, 0.0, yaw, 2, false)
    -- soft fill light from just beside the camera, so night shots are readable too
    native("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
        cx + 0.6, cy, cz + 0.5, 255, 244, 230, 7.0, 3.0)
end

local function endJob(mode)
    if job then
        closePhoto()
        stopRoute()
        if job.zoneBlip then table.insert(removing, { id = job.zoneBlip, tries = 300 }) end
        if job.marker then GameUI.remove_blip(job.marker) end
        if job.pin then GameUI.remove_blip(job.pin) end
        mark = nil
        if job.car and mode ~= "release" and exists(job.car)
            and native("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", playerPed(), false) ~= job.car then
            native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", job.car, true, true)
            native("VEHICLE::DELETE_VEHICLE", "buf->", buffer.fromstring(job.car))
        end
        cast:cleanup(mode or "delete")
        job = nil
    end
    nextOffer = math.random(45, 150)
    vise.log("hitman: next contract in " .. nextOffer .. " s")
end

local BANDS = { { "short", 200, 800 }, { "medium", 800, 2500 }, { "long", 2500, 6000 } }

-- a real place in a random distance band, plus how far away it is
local function pickZone()
    local x, y = coords(playerPed())
    if not x then return nil end
    local bands = { {}, {}, {} }
    for _, p in PLACES do
        local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
        for i, b in BANDS do
            if d >= b[2] and d < b[3] then table.insert(bands[i], { place = p, dist = d, band = i }) end
        end
    end
    local open = {}
    for _, list in bands do
        if #list > 0 then table.insert(open, list) end
    end
    if #open == 0 then return nil end
    local list = open[math.random(#open)]
    return list[math.random(#list)]
end

local function km(metres)
    if metres < 1000 then return math.floor(metres / 10) * 10 .. " m" end
    return string.format("%.1f km", metres / 1000)
end

-- conditions cost pay if broken; bonuses only ever add to it
local GUARD_BONUS = 750   -- optional, per bodyguard taken out
local BONUSES = {
    knife = { pay = 1000, text = "knife kill up close" },
    long = { pay = 800, text = "shot from 60 m or more" },
}

-- enterable shops and gas stations. Positions from "GTA VI Landmarks Data" by gtadb.org and
-- contributors (CC BY 4.0, https://map.gtadb.org), via Kerosene; filtered and reformatted
local ENTERABLE = {
    { name = "Phil's Ammu-Nation", x = -1812, y = -2463 },
    { name = "Redshaw's Gas & General Store", x = -3162, y = 6973 },
    { name = "Xero Gas Station", x = -2698, y = 4179 },
    { name = "Empowered", x = -1308, y = 2894 },
    { name = "NOLA", x = -6889, y = 281 },
    { name = "Woodhatch Gunsmith", x = -6760, y = -94 },
    { name = "Xero Gas Station", x = -6234, y = -763 },
    { name = "Burger Shot", x = -2551, y = -3380 },
    { name = "Hamlet Shopping Plaza", x = -2248, y = -3241 },
    { name = "Rattlers", x = -2546, y = -3326 },
    { name = "Vinylism", x = -2550, y = -3365 },
    { name = "24/7 Supermarket", x = -1993, y = -5345 },
    { name = "Arrow Gas Station", x = -2152, y = -5219 },
    { name = "Reynold's Pharmacy", x = -1094, y = 6484 },
    { name = "Trotman's Super Market", x = -1124, y = 6475 },
    { name = "Gellhorn Outfitters", x = -6748, y = 4031 },
    { name = "Pawn & Gun", x = -6345, y = 3366 },
    { name = "Ammu Nation", x = -6411, y = -6346 },
    { name = "Arrow Gas Station", x = -304, y = 4202 },
    { name = "Evergreen Mall", x = -334, y = 4052 },
    { name = "Xero Gas Station", x = 171, y = 4021 },
    { name = "Randy's Big Gas Mart", x = -4836, y = -3389 },
    { name = "Adelphila? Jewelry", x = 1764, y = -156 },
    { name = "Alpha Sports", x = 1814, y = 1306 },
    { name = "Alpha Sports", x = 1721, y = 1181 },
    { name = "Beta Audio and Electronics", x = 1789, y = 1306 },
    { name = "City Picnic Market", x = 1761, y = 1217 },
    { name = "Fleeca", x = 1704, y = 58 },
    { name = "Larry's Lagoon", x = 1841, y = 1304 },
    { name = "Ocean Beach Pharmacy", x = 1750, y = 1292 },
    { name = "Pharmacy", x = 1450, y = 489 },
    { name = "Sandeep Plaza", x = 1771, y = 1370 },
    { name = "This / That", x = 1749, y = 578 },
    { name = "Diamond Dawgs", x = 1511, y = 1759 },
    { name = "Fleeca", x = 1506, y = 1812 },
    { name = "Hobbs Milford", x = 1463, y = 1764 },
    { name = "247 Supermarket", x = -428, y = 1636 },
    { name = "Liquor Store", x = -659, y = 1210 },
    { name = "Perkins Deli", x = -370, y = 1549 },
    { name = "Rideout Customs", x = -870, y = 972 },
    { name = "Status Auto Imports", x = -562, y = 1467 },
    { name = "Vice City Pawn", x = -660, y = 1162 },
    { name = "Vice City Shopping Plaza", x = -424, y = 1593 },
    { name = "Callus Footwear", x = -210, y = 2235 },
    { name = "Ferruccio Tucci", x = -245, y = 2212 },
    { name = "Roval", x = -342, y = 2252 },
    { name = "This / That", x = -236, y = 2320 },
    { name = "Copyshop", x = -458, y = -340 },
    { name = "Aline's Thrift Store", x = -1012, y = 1422 },
    { name = "Jeudy's Food Depot", x = -942, y = 1545 },
    { name = "Oma Ponya Tattoo-Matheo's Jewelry-Variety Store", x = -1059, y = 1402 },
    { name = "Vetiver Minimarket", x = -1007, y = 1497 },
    { name = "Zenon's Pawn Shop", x = -1119, y = 1320 },
    { name = "Farmacia", x = -1208, y = -42 },
    { name = "Little Cuba Souvenir Shop", x = -1219, y = 15 },
    { name = "Shoreline Market", x = -284, y = 159 },
    { name = "Vape & Smoke Shop", x = -1216, y = 82 },
    { name = "Donovan Banks & Co.", x = -1204, y = -1724 },
    { name = "Bump & Grind", x = -1379, y = 796 },
    { name = "Core Software", x = -1360, y = 802 },
    { name = "Harmon & Fenix", x = -1371, y = 802 },
    { name = "ShoreFront", x = -1347, y = 801 },
    { name = "Vice City Gun & Pawn", x = -1252, y = 642 },
    { name = "Pawn Shop", x = -1448, y = -606 },
    { name = "A1 Fashions", x = -1680, y = -2092 },
    { name = "Gator Plaza", x = -1829, y = -2443 },
    { name = "Mami's Grocery Market", x = -1685, y = -2100 },
    { name = "Marlin Motors", x = -1632, y = -1751 },
    { name = "Strip Mall", x = -1662, y = -2086 },
    { name = "Wholesale Furniture Outlet", x = -1558, y = -1631 },
    { name = "Block Books", x = -356, y = 1839 },
    { name = "Iron & Oak", x = -270, y = 1832 },
    { name = "Stock 305", x = -343, y = 1771 },
    { name = "Fenestra Plaza", x = -629, y = -930 },
    { name = "Podium Sports", x = -912, y = -1017 },
    { name = "Slinger", x = -887, y = -1034 },
    { name = "Tech Point", x = -682, y = -840 },
}

-- some jobs put the target indoors, at one of those places
local INDOOR_CHANCE = 1 / 6
local function pickIndoor()
    local x, y = coords(playerPed())
    if not x then return nil end
    local open = {}
    for _, e in ENTERABLE do
        local d = math.sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2)
        if d >= 200 and d < 6000 then
            -- the list has no heights, so borrow one from the closest known place until you get there
            local z, best = 10, math.huge
            for _, p in PLACES do
                local near = (p.x - e.x) ^ 2 + (p.y - e.y) ^ 2
                if near < best then z, best = p.z, near end
            end
            local band = if d < 800 then 1 elseif d < 2500 then 2 else 3
            table.insert(open, { place = { name = e.name, x = e.x, y = e.y, z = z }, dist = d, band = band })
        end
    end
    if #open == 0 then return nil end
    return open[math.random(#open)]
end

-- the real floor height, probed from about your own height once you're close
local function floorAt(zone)
    local px, py, pz = coords(playerPed())
    if not pz then return end
    local out, normal = buffer.create(16), buffer.create(64)
    if native("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b",
        zone.x, zone.y, pz + 1.5, out, normal) == true then
        zone.z = buffer.readf32(out, 0)
    end
end

local function offer()
    local pick = pickZone()
    if not pick then nextOffer = 15; return end
    tidyThread()
    local pool = table.clone(LOOKS)
    local target = table.remove(pool, math.random(#pool))
    local terms = {}
    local client = CLIENTS[math.random(#CLIENTS)]
    if math.random() < client.quiet then table.insert(terms, "quiet") end
    if math.random() < client.police then table.insert(terms, "police") end
    local level = rank()
    local vip = level >= 2 and math.random() < 0.25
    local guards = if vip then math.random(1, 2) else 0
    local moving = math.random() < 0.5
    local pay = 1200 + pick.band * 800 + math.random(0, 8) * 100
    pay = math.floor(pay * (1 + 0.15 * (level - 1)) * (if guards == 2 then 3 elseif guards == 1 then 2.5 else 1))
    pay = math.floor(pay * client.pay / 50 + 0.5) * 50
    -- never a VIP, never two in a row, and not until you've done a couple of jobs
    local ambush = not vip and not lastAmbush and stats.done >= 2 and math.random() < AMBUSH_CHANCE
    lastAmbush = ambush
    local bonus = if math.random() < 0.5 then "knife" else "long"
    local extra = BONUSES[bonus].pay * (if vip then 2 else 1)
    local inside = if not vip and not ambush and math.random() < INDOOR_CHANCE then pickIndoor() else nil
    local indoor = inside ~= nil
    if inside then
        pick, moving = inside, false
        pay = math.floor((1200 + pick.band * 800 + math.random(0, 8) * 100) * (1 + 0.15 * (level - 1)) * client.pay / 50 + 0.5) * 50
    end
    job = { indoor = indoor, state = "offer", file = math.random(1000, 9999), client = client, ambush = ambush, wait = 240, guardCount = guards, downed = {}, target = target, decoys = pool, pay = pay, terms = terms, vip = vip,
            moving = moving, bonus = bonus, extra = extra, zone = pick.place, broken = {}, guards = {} }
    local words = { if vip then client.vipOpen else client.open,
        string.format(client.fee, pay, pick.place.name, km(pick.dist)) }
    if vip then table.insert(words, string.format(client.guards, guards, GUARD_BONUS)) end
    if moving then table.insert(words, client.moving) end
    for _, t in terms do table.insert(words, client.terms[t]) end
    table.insert(words, string.format(client[bonus], extra))
    table.insert(words, client.ask)
    say(table.concat(words, " "))
end

local function accept()
    local z = job.zone
    -- circle is off-centre so the middle doesn't give him away
    local cx, cy = z.x + math.random(-40, 40), z.y + math.random(-40, 40)
    local blip = native("MAP::BLIP_ADD_FOR_RADIUS", "u32,v3,f32,b->i32", STYLE,
        cx, cy, z.z, RADIUS, true)
    if blip and blip ~= 0 then
        job.zoneBlip = blip
        native("MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,i32->b", blip, true, RED)
        nameBlip(blip, ZONE_LABEL, "Target Zone")
    else
        vise.log("hitman: red zone did not draw")
    end
    local pin, why = namedBlip({ coords = { x = cx, y = cy, z = z.z }, style = OBJECTIVE, color = RED },
        ZONE_LABEL, "Target Zone")
    job.pin = pin
    if pin then
        -- GPS line to the zone; slot 1 leaves your own waypoint alone
        local sent = native("VISE::_START_GPS_ROUTE_TO_BLIP", "i32,u32,u32,i32->i32", GPS_SLOT, ROUTE_COLOUR, 0, pin)
        job.routed = sent ~= nil and sent ~= 0
        if not job.routed then vise.log("hitman: GPS route did not start") end
    else
        vise.log("hitman: zone pin: " .. tostring(why))
    end
    job.state = "hunt"
    say(job.target.desc .. " Last seen in the Target Zone. " .. job.client.brief)
end

-- a position the game wrote into a buffer; try both ways it may be laid out
local function readSpot(at, x, y, z)
    for _, step in { 8, 4 } do
        local rx, ry, rz = buffer.readf32(at, 0), buffer.readf32(at, step), buffer.readf32(at, step * 2)
        if (rx - x) ^ 2 + (ry - y) ^ 2 < 2.5 ^ 2 and math.abs(rz - z) < 2.5 then return rx, ry, rz end
    end
    return nil
end

-- walkable spots near the shop's own location that the game counts as indoors, nearest first
local function indoorSpots(zone)
    local spots = {}
    for _, radius in { 0, 2, 4, 6, 8, 11 } do
        for k = 0, if radius == 0 then 0 else 7 do
            local x = zone.x + math.cos(k * math.pi / 4) * radius
            local y = zone.y + math.sin(k * math.pi / 4) * radius
            local at = buffer.create(64)
            if native("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x, y, zone.z, false, at, 0) == true then
                local sx, sy, sz = readSpot(at, x, y, zone.z)
                if sx then
                    local inside = native("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", sx, sy, sz + 0.5)
                    if inside and inside ~= 0 and native("INTERIOR::IS_VALID_INTERIOR", "i32->b", inside) == true then
                        table.insert(spots, { x = sx, y = sy, z = sz })
                    end
                end
            end
        end
    end
    return spots
end

-- only accept a spot with no wall between the target and the shop's location
local function moveInside(mine, ped)
    local ox, oy, oz = coords(ped)
    if not ox then return end
    local spots = indoorSpots(mine.zone)
    for _, p in spots do
        placeAt(ped, p.x, p.y, p.z)
        if native("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_COORD", "h,v3,b,b->b", ped,
            mine.zone.x, mine.zone.y, mine.zone.z + 1.0, false, false) == true then
            native("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
            mine.inside, mine.at = true, { x = p.x, y = p.y }
            mine.spots = spots
            vise.log(string.format("hitman: target indoors at %s (%d spots)", mine.zone.name, #spots))
            return
        end
    end
    placeAt(ped, ox, oy, oz)
    vise.log(string.format("hitman: no safe indoor spot at %s (%d spots), target stays outside",
        mine.zone.name, #spots))
end

local function spawnCrowd()
    local mine = job
    mine.state = "spawning"
    if mine.indoor then floorAt(mine.zone) end
    local pool = table.clone(mine.decoys)
    local function draw() return table.remove(pool, math.random(#pool)) end
    local people = {}
    for i = 1, if mine.vip then 4 - mine.guardCount else 3 do table.insert(people, draw()) end
    table.insert(people, math.random(#people + 1), mine.target)
    if mine.vip then
        -- bodyguards go last and stand beside the target
        for i = 1, mine.guardCount do
            local guard = table.clone(draw())
            guard.guard = i
            table.insert(people, guard)
        end
    end
    local turn = math.random() * 6.28
    local function spawnNext(i)
        if job ~= mine then return end
        local person = people[i]
        if not person then
            if mine.ped then
                mine.state = "live"
                mine.home = { x = mine.zone.x, y = mine.zone.y, z = mine.zone.z }
                local way = math.random() * 6.28
                mine.away = { x = mine.zone.x + math.cos(way) * 35, y = mine.zone.y + math.sin(way) * 35, z = mine.zone.z }
                mine.moveIn, mine.leg = 20, 0
                -- about half of movers without bodyguards take the car now and then
                if mine.moving and not mine.vip and math.random() < 0.5 then
                    mine.trip = { stage = "wait", t = math.random(20, 35) }
                end
                if mine.indoor then
                    -- the client planted a tracker, so indoor targets are pinged on arrival
                    mine.spotted = true
                    pingTarget()
                    local hours = ({ 2, 3, 6, 11 })[math.random(4)]
                    local line = if mine.inside then mine.client.indoor else mine.client.tracked
                    say(string.format(line, hours) .. " Reply for a photo.")
                elseif mine.moving then
                    -- movers are marked straight away, over the head and on the map
                    mine.spotted = true
                    pingTarget()
                    say(mine.client.walking .. " Reply for a photo.")
                else
                    say(mine.client.onsite .. " Reply for a photo.")
                end
            else
                endJob()
                say(mine.client.noshow)
            end
            return
        end
        local a = turn + i * 6.28 / #people
        local x, y = mine.zone.x + math.cos(a) * 8, mine.zone.y + math.sin(a) * 8
        local opts = { model = person.model, x = x, y = y, z = mine.zone.z, search_radius = 6,
                       behavior = "wander", wander_radius = 10, timeout_ms = 6000 }
        if mine.indoor and person == mine.target then opts.behavior = "none" end
        if person.guard then
            if mine.at then
                opts.x, opts.y = mine.at.x + (if person.guard == 1 then 2.5 else -2.5), mine.at.y
            end
            opts.loadout = NpcDirector.LOADOUTS.POLICE_OFFICER
            opts.behavior = "none"
        end
        cast:spawn_async(opts, function(ped, err)
            if job ~= mine then return end
            if ped and person == mine.target then
                mine.ped, mine.at = ped, { x = x, y = y }
                if mine.indoor then moveInside(mine, ped) end
            end
            if ped and person.guard then table.insert(mine.guards, ped) end
            if err then vise.log("hitman: spawn: " .. err) end
            spawnNext(i + 1)
        end)
    end
    spawnNext(1)
end

local function f32bits(n)
    local b = buffer.create(4)
    buffer.writef32(b, 0, n)
    return buffer.readu32(b, 0)
end
local function cell(low, high) return string.format("0x%08X%08X", high, low) end

-- on foot only, with a time limit, so nobody ends up stuck in a car
local function walk(ped, x, y, z)
    local zero = cell(0, 0)
    native("TASK::TASK_GO_STRAIGHT_TO_COORD", "h,u64,u64,u64,u64,u64,u64,u64,u64,u64,u64->", ped,
        cell(f32bits(x), f32bits(y)), cell(f32bits(z), 0), cell(f32bits(1.0), 30000), cell(1, 0),
        cell(f32bits(40000.0), 0), zero, zero, zero, zero, zero)
end

-- short car trips. Every stage has a time limit and ends with the target back on foot
local okHelpers, Helpers = pcall(require, "vise_helpers")
local CAR_MODEL = "comet2"

local function inCar(ped) return native("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true end

-- the nearest bit of road, so the car doesn't appear inside a wall
local function roadNear(x, y, z)
    local at, heading = buffer.create(64), buffer.create(16)
    if native("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b", x, y, z, at, heading, 1) == true then
        for _, step in { 8, 4 } do   -- try both ways the game may lay out a position
            local rx, ry, rz = buffer.readf32(at, 0), buffer.readf32(at, step), buffer.readf32(at, step * 2)
            if (rx - x) ^ 2 + (ry - y) ^ 2 < 30 ^ 2 and math.abs(rz - z) < 10 then
                return rx, ry, rz, math.rad(buffer.readf32(heading, 0))
            end
        end
    end
    return x + 6, y, z, 0
end

-- somewhere real to drive to
local BANKS = { "Bank", "Fleeca", "Lombank", "ShoreFront", "Payday Loans" }
local STAYS = { "Apartments", "Condos", "Hotel" }
local SHOPS = { "247", "Mart", "Store", "Market", "Pawn", "Supply", "Guns", "Ammu", "Firearms", "Outfitters",
    "Liquor", "Thrift", "Traders", "Food Center", "RON Stop", "Xero", "Casa de" }
local function has(name, words)
    for _, word in words do
        if string.find(name, word, 1, true) then return true end
    end
    return false
end
local function kindOf(name)
    if has(name, { "Charger", "Drive-Thru", "Peanuts" }) then return nil end
    if has(name, BANKS) then return "bank" end
    if has(name, STAYS) then return "apartment" end
    if has(name, SHOPS) then return "shop" end
    return "business"
end
-- "Albany Hotel Poolside Bar" is really a trip to the Albany Hotel
local function building(name)
    local stay = string.match(name, "^(.-Apartments)") or string.match(name, "^(.-Condos)")
        or string.match(name, "^(.-Hotel)")
    return if stay then "the " .. stay else name
end

-- pick a kind of place first, so it isn't a corner shop every time
local lastKind = nil
local function destinationFrom(x, y)
    local found, kinds = {}, {}
    local function consider(kind, place)
        local d = math.sqrt((place.x - x) ^ 2 + (place.y - y) ^ 2)
        if not kind or d < 100 or d > 700 then return end
        if not found[kind] then
            found[kind] = {}
            table.insert(kinds, kind)
        end
        table.insert(found[kind], { place = place, dist = d })
    end
    for _, p in PLACES do consider(kindOf(p.name), p) end
    if #kinds == 0 then return nil end
    local i = math.random(#kinds)
    if kinds[i] == lastKind and #kinds > 1 then i = i % #kinds + 1 end
    lastKind = kinds[i]
    local near = found[lastKind]
    table.sort(near, function(a, b) return a.dist < b.dist end)
    local p = near[math.random(math.min(3, #near))].place
    local name = if lastKind == "apartment" then building(p.name) else p.name
    return { name = name, x = p.x, y = p.y, z = p.z, kind = lastKind }
end

local function seenByPlayer(x, y, z)
    local bx, by = buffer.create(4), buffer.create(4)
    local on = native("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, bx, by) == true
    local px, py = coords(playerPed())
    return on and px ~= nil and (x - px) ^ 2 + (y - py) ^ 2 < 250 ^ 2
end

-- out of the car and in on foot; the destination becomes their new hangout
local function arrive()
    local place = job.trip.dest
    native("PED::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", job.ped, false, false)
    walk(job.ped, place.x, place.y, place.z)
    job.home = { x = place.x, y = place.y, z = place.z }
    job.away = { x = place.x + 8, y = place.y + 8, z = place.z }
    job.trip, job.moveIn, job.leg = nil, 50, 0
    vise.log("hitman: target arrived at " .. place.name)
end

local function walkOnly(why)
    vise.log("hitman: car trip off: " .. why)
    job.trip, job.moveIn = nil, 10
end

local function driveTrip(dt)
    local trip, ped = job.trip, job.ped
    trip.t -= dt
    if trip.stage == "wait" then
        if trip.t > 0 then return end
        if not trip.dest then
            local x, y = coords(ped)
            if not x then return end
            trip.dest = destinationFrom(x, y)
            if not trip.dest then return walkOnly("nowhere close to drive to") end
        end
        if job.car and exists(job.car) then
            local x, y = coords(ped)
            local cx, cy = coords(job.car)
            if x and cx and (x - cx) ^ 2 + (y - cy) ^ 2 < 30 ^ 2 then
                native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, job.car, 8000, -1, 1.0, 0)
                trip.stage, trip.t, trip.warped = "enter", 10, false
                return
            end
        end
        local x, y, z = coords(ped)
        if not x then return end
        local rx, ry, rz, heading = roadNear(x, y, z)
        trip.spawn = okHelpers and Helpers.spawn_vehicle_tracked(CAR_MODEL, rx, ry, rz, heading, 10) or nil
        if not trip.spawn then return walkOnly("no car available") end
        trip.stage = "spawn"
    elseif trip.stage == "spawn" then
        local status, car = trip.spawn:poll(dt)
        if status == "pending" then return end
        if status ~= "ready" then return walkOnly("car " .. status) end
        job.car = car
        native("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, car, 8000, -1, 1.0, 0)
        trip.stage, trip.t, trip.warped = "enter", 10, false
    elseif trip.stage == "enter" then
        if inCar(ped) then
            native("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", job.car, true, true, false)
            local d = trip.dest
            local rx, ry, rz = roadNear(d.x, d.y, d.z)
            trip.park = { x = rx, y = ry, z = rz }
            native("TASK::_TASK_VEHICLE_DRIVE_TO_COORD_2", "h,v3,f32,i32,i32,f32,f32->",
                job.car, rx, ry, rz, 10.0, 0, 0x104083, 6.0, 8.0)
            trip.stage, trip.total, trip.still, trip.last = "drive", 0, 0, nil
            if not trip.told then
                trip.told = true
                say(string.format(job.client.drive, d.name))
            end
        elseif trip.t <= 0 then
            if trip.warped then return walkOnly("couldn't get in") end
            native("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, job.car, -1)
            trip.warped, trip.t = true, 3
        end
    elseif trip.stage == "drive" then
        if not inCar(ped) then
            trip.stage, trip.t = "wait", 20
            return
        end
        local x, y, z = coords(ped)
        if not x then return end
        trip.total += dt
        if trip.last and (x - trip.last.x) ^ 2 + (y - trip.last.y) ^ 2 < 3 ^ 2 then
            trip.still += dt
        else
            trip.still, trip.last = 0, { x = x, y = y }
        end
        if (x - trip.park.x) ^ 2 + (y - trip.park.y) ^ 2 < 18 ^ 2 then
            native("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, job.car, 27, 3000)
            trip.stage, trip.t = "brake", 3
        elseif trip.still > 25 or trip.total > 150 then
            -- stuck or lost: finish the trip for them, but only while you aren't looking
            if not seenByPlayer(x, y, z) or trip.total > 240 then
                local d = trip.dest
                native("PED::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
                native("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, d.x, d.y, d.z,
                    false, false, false, 0.0)
                arrive()
            end
        end
    elseif trip.stage == "brake" and trip.t <= 0 then
        arrive()
    end
end

-- a short stroll to a second spot and back, with long pauses in between
-- indoor targets drift between the checked spots and look around, so they're not statues
local function idle(dt)
    if job.alarm or not exists(job.ped) or dead(job.ped) then return end
    job.idle = (job.idle or 4) - dt
    if job.idle > 0 then return end
    job.idle = 5 + math.random() * 6
    local x, y, z = coords(job.ped)
    if not x then return end
    if not job.inside then
        -- never got inside: let them wander where they are
        if not job.loose then
            job.loose = true
            NpcDirector.set_ambient_wander(job.ped, { x = x, y = y, z = z, radius = 8 })
        end
        return
    end
    local near = {}
    for _, p in job.spots or {} do
        local far = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
        if far > 1.5 and far < 6 and math.abs(p.z - z) < 1.5
            and native("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_COORD", "h,v3,b,b->b", job.ped, p.x, p.y, p.z + 1.0, false, false) == true then
            table.insert(near, p)
        end
    end
    if #near > 0 and math.random() < 0.6 then
        local p = near[math.random(#near)]
        walk(job.ped, p.x, p.y, p.z)
    else
        local a = math.random() * 6.28
        native("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", job.ped, x + math.cos(a) * 3, y + math.sin(a) * 3, z, 3000)
    end
end

-- bodyguards draw their guns, stay at the principal's side and keep watch
local UNARMED = 0xA2719263
local function guardDuty(dt)
    if job.alarm or #job.guards == 0 or not exists(job.ped) or dead(job.ped) then return end
    job.watch = (job.watch or 0) - dt
    if job.watch > 0 then return end
    job.watch = 1.5
    local x, y, z = coords(job.ped)
    if not x then return end
    local me = playerPed()
    local px, py = coords(me)
    if not job.posted then
        job.posted = {}
        -- or the sight of drawn guns sends their own boss running
        native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", job.ped, true)
    end
    for i, guard in job.guards do
        if exists(guard) and not dead(guard) then
            local post = job.posted[i]
            if not post then
                post = { look = 0 }
                job.posted[i] = post
                native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", guard, true)
            end
            -- the weapon can arrive a few frames after spawning, so keep asking
            local weapon = native("WEAPON::GET_BEST_PED_WEAPON", "h,b->u32", guard, false)
            if weapon and weapon ~= 0 and weapon ~= UNARMED then
                native("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", guard, weapon, true, 0, false, false, 0)
            end
            local side = if i == 1 then 2.2 else -2.2
            local gx, gy = coords(guard)
            post.look -= 1.5
            if gx and (gx - x - side) ^ 2 + (gy - y) ^ 2 > 2.5 ^ 2 then
                walk(guard, x + side, y, z)
                post.look = 3
            elseif gx and post.look <= 0 then
                post.look = 3 + math.random() * 3
                local tx, ty
                if px and (px - gx) ^ 2 + (py - gy) ^ 2 < 18 ^ 2 then
                    tx, ty = px, py   -- you're close: they watch you
                else
                    local a = math.atan2(gy - y, gx - x) + (math.random() - 0.5) * 2.4   -- scan outward
                    tx, ty = gx + math.cos(a) * 6, gy + math.sin(a) * 6
                end
                native("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", guard, tx, ty, z, 2500)
            end
        end
    end
end

local function stroll(dt)
    if job.indoor then return idle(dt) end
    if not job.moving or job.alarm then return end
    if job.trip then return driveTrip(dt) end
    job.moveIn -= dt
    if job.moveIn > 0 then return end
    job.moveIn = math.random(50, 70)
    job.leg += 1
    local to = if job.leg % 2 == 1 then job.away else job.home
    walk(job.ped, to.x, to.y, to.z)
end

-- bodyguards turn on you once shooting starts nearby or one of them or the target falls
local function alarm()
    if job.alarm or #job.guards == 0 then return end
    local me = playerPed()
    local x, y = coords(job.ped)
    local px, py = coords(me)
    local near = x and px and (x - px) ^ 2 + (y - py) ^ 2 < 60 ^ 2
    local trouble = dead(job.ped) or (near and native("PED::IS_PED_SHOOTING", "h->b", me) == true)
    for _, guard in job.guards do
        if exists(guard) and dead(guard) then trouble = true end
    end
    if not trouble then return end
    job.alarm = true
    if exists(job.ped) then native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", job.ped, false) end
    for _, guard in job.guards do
        if exists(guard) and not dead(guard) then
            native("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", guard, false)
            NpcDirector.set_combat_target(guard, me)
        end
    end
    show("bodyguards are on to you!", 6)
end

-- it was a setup: no target, just armed men
local function spawnAmbush()
    local mine = job
    mine.state = "spawning"
    mine.gunmen = {}
    local turn = math.random() * 6.28
    local function spawnNext(i)
        if job ~= mine then return end
        if i > 3 then
            if #mine.gunmen == 0 then
                endJob()
                say(mine.client.noshow)
                return
            end
            mine.state = "ambush"
            for _, man in mine.gunmen do NpcDirector.set_combat_target(man, playerPed()) end
            say(mine.client.ambush, true)
            return
        end
        local a = turn + i * 2.09
        cast:spawn_async({ model = mine.decoys[i].model, x = mine.zone.x + math.cos(a) * 14,
                           y = mine.zone.y + math.sin(a) * 14, z = mine.zone.z, search_radius = 8,
                           behavior = "none", loadout = NpcDirector.LOADOUTS.POLICE_OFFICER, timeout_ms = 6000 },
            function(ped, err)
                if job ~= mine then return end
                if ped then table.insert(mine.gunmen, ped) end
                if err then vise.log("hitman: spawn: " .. err) end
                spawnNext(i + 1)
            end)
    end
    spawnNext(1)
end

local function haggle()
    local client = job.client
    job.haggled, job.wait = true, 240
    local roll = math.random()
    if roll < client.raise then
        job.pay = math.floor(job.pay * (1 + math.random(client.bump[1], client.bump[2]) / 100))
        say(string.format(client.yes, job.pay))
    elseif roll < client.raise + client.pull then
        endJob()
        nextOffer = math.random(30, 60)
        say(client.pulled)
    else
        say(string.format(client.no, job.pay))
    end
end

local function onReply(id)
    inThread += 1   -- the player's reply is a bubble too
    if id == "photo" and job and job.state == "live" then
        -- shown once the phone is out of the way
        job.photoWanted = 5
        vise.log("hitman: photo requested")
        return
    end
    if not job or job.state ~= "offer" then return end
    if id == "accept" then
        accept()
    elseif id == "haggle" and not job.haggled then
        haggle()
    elseif id == "decline" then
        local client = job.client
        endJob()
        nextOffer = 12
        say(client.declined)
    end
end

contact = PhoneComms.contact({
    id = "hitman_unknown",
    name = "Unknown Number",
    on_reply = function(id) onReply(id) end,
    on_call = function() say("No calls. Text.") end,   -- also brings the choices back
})

local function toggle()
    active = not active
    if active then
        nextOffer = 3
        show("contracts ON. Check your phone in a few seconds.")
    else
        if job and job.state ~= "owed" and job.state ~= "review" then endJob() end
        show("contracts OFF.")
    end
end

-- "Contracts" tile on the phone's home screen; clicking it shows your record at the top of the screen
local panel = { left = 0, age = 0, onTile = false }

local function openApp(how)
    if panel.left > 0 and panel.age < 0.7 then return end   -- one click can be seen twice
    vise.log("hitman: app click (" .. how .. ")")
    if panel.left > 0 then
        toggle()
        if active then say("You're on the books, Agent 67. Stand by.") else say("You're off the books, Agent 67.") end
    end
    panel.left, panel.age = 15, 0
end
local app, appWait, appIcon, appError = nil, 0, nil, nil

-- the phone needs an icon or it refuses the app: a white crosshair on red
local function crosshair()
    local size = 64
    local pixels = buffer.create(size * size * 4)
    for y = 0, size - 1 do
        for x = 0, size - 1 do
            local dx, dy = x - 31.5, y - 31.5
            local d = math.sqrt(dx * dx + dy * dy)
            local white = (d > 16 and d < 21) or d < 4
                or ((math.abs(dx) < 2.5 or math.abs(dy) < 2.5) and d > 10 and d < 27)
            local i = (y * size + x) * 4
            buffer.writeu8(pixels, i, if white then 255 else 190)
            buffer.writeu8(pixels, i + 1, if white then 255 else 30)
            buffer.writeu8(pixels, i + 2, if white then 255 else 45)
            buffer.writeu8(pixels, i + 3, 255)
        end
    end
    return vise.gameui.picture_rgba("hitman_icon", size, size, pixels)
end

local function appFailed(why)
    why = tostring(why)
    if why ~= appError then
        appError = why
        vise.log("hitman: phone app not added yet: " .. why)
    end
end

local function phoneApp(dt)
    local phone = vise.gameui and vise.gameui.phone
    if not phone then return appFailed("this VISE has no phone functions") end
    if not app then
        appWait -= dt
        if appWait > 0 then return end
        appWait = 2
        if not appIcon then
            local ok, key, why = pcall(crosshair)
            if not ok or type(key) ~= "string" then return appFailed("icon: " .. tostring(if ok then why else key)) end
            appIcon = key
        end
        local ok, id, why = pcall(phone.app_add, "hitman_contracts", "Contracts", appIcon)
        if ok and type(id) == "number" then
            app = id
            vise.log("hitman: phone app registered")
        else
            appFailed(if ok then why else id)
        end
        return
    end
    local ok, opened = pcall(phone.app_poll, app)
    if ok and type(opened) == "number" and opened > 0 then openApp("phone") end
end

local function pad(button)
    local ok, down = pcall(vise.input.pad_just_pressed, button)
    return ok and down
end

-- backup for clicks the phone doesn't report: Enter while the cursor is on our icon
local function tileClick(dt)
    panel.left = math.max(0, panel.left - dt)
    panel.age += dt
    local phone = vise.gameui and vise.gameui.phone
    if not phone then return end
    local ok, up = pcall(phone.is_open)
    if ok and up == false then panel.onTile = false; return end
    local found, row = pcall(phone.selected_app)
    if found and type(row) == "table" then panel.onTile = row.display_name == "Contracts" end
    if panel.onTile and (tapped("ENTER") or pad("A")) then openApp("key") end
end

vise.ui.on_hud(function()
    local ui = vise.ui
    local screenWidth = ui.viewport_size()
    local w = math.min(680, screenWidth - 40)
    local x, y = (screenWidth - w) / 2, 24
    local function box(h)
        ui.draw_rect(x, y, w, h, 0.05, 0.05, 0.07, 0.9, 8)
        ui.draw_rect(x, y, w, 3, 0.95, 0.18, 0.22, 1)
    end
    local function write(px, py, text, grey)
        local c = if grey then 0.62 else 1
        ui.draw_text(px, py, text, c, c, c, 1)
    end

    if panel.left > 0 then
        box(150)
        local level = rank()
        local nxt = RANKS[level + 1]
        write(x + 18, y + 14, "AGENT 67  |  CONTRACTS")
        local status = if not active then "Off duty" elseif job then "On a job" else "Waiting for work"
        write(x + w - 18 - ui.measure_text(status), y + 14, status, true)
        local cells = {
            { "Rank", RANKS[level][2] },
            { "Reputation", if nxt then stats.rep .. " / " .. nxt[1] else tostring(stats.rep) },
            { "Total earned", "$" .. math.floor(stats.earned) },
            { "Jobs done", tostring(stats.done) },
            { "Clean rate", if stats.done > 0 then math.floor(stats.clean / stats.done * 100 + 0.5) .. "%" else "-" },
            { "Bonuses / Failed", stats.bonuses .. " / " .. stats.failed },
        }
        for i, c in cells do
            local cx = x + 18 + ((i - 1) % 3) * (w - 36) / 3
            local cy = y + 42 + math.floor((i - 1) / 3) * 36
            write(cx, cy, c[1], true)
            write(cx, cy + 16, c[2])
        end
        write(x + 18, y + 124, if active then "Click Contracts again to STOP" else "Click Contracts again to START", true)
        y += 158
    end
end)

local function watch()
    local me = playerPed()
    local shooting = native("PED::IS_PED_SHOOTING", "h->b", me) == true
    if shooting then job.shot = true end
    for _, guard in job.guards do
        if exists(guard) and dead(guard) then job.downed[guard] = true end
    end
    for _, t in job.terms do
        if t == "quiet" and shooting and native("WEAPON::_IS_PED_CURRENT_WEAPON_SILENCED", "h->b", me) ~= true then
            job.broken[t] = "it was loud"
        end
        if t == "police" and (native("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me) or 0) > 0 then
            job.broken[t] = "the police are involved"
        end
    end
end

local function bonusEarned()
    local me = playerPed()
    local x, y = coords(job.ped)
    local px, py = coords(me)
    if not x or not px then return false end
    local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
    if job.bonus == "long" then return job.shot == true and d >= 60 end
    local held = buffer.create(4)
    native("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, held, 0, false)
    local hash = buffer.readu32(held, 0)
    local knife = hash == 0xDB21AC8C or native("WEAPON::_IS_WEAPON_KNIFE", "u32->b", hash) == true
    vise.log(string.format("hitman: kill with weapon 0x%08X at %.1f m, shots fired %s", hash, d, tostring(job.shot == true)))
    return knife and d <= 4 and not job.shot
end

local function killed()
    job.won = bonusEarned()
    mark = nil
    job.state, job.wait = "review", if job.vip then 25 else 12
    say(job.client.down)
end

local function payOut()
    if not job.settled then
        job.settled = true
        local n = 0
        for _ in job.broken do n += 1 end
        job.faults = n
        job.guardPay = 0
        for _ in job.downed do job.guardPay += GUARD_BONUS end
        job.pay = math.floor(job.pay * math.max(0.2, 1 - 0.4 * n)) + (if job.won then job.extra else 0) + job.guardPay
            - (if job.photoPaid then PHOTO_FEE else 0)
    end
    local client, ambush = job.client, job.ambush
    local paid = tonumber(native("VISE::_BANK_CREDIT", "i64->i64", job.pay))
    if paid and paid > 0 then
        local faults = {}
        for _, why in job.broken do table.insert(faults, why) end
        local won, extra, clean, guardPay = job.won, job.extra, job.faults == 0, job.guardPay
        local before = rank()
        record({ done = 1, earned = job.pay, rep = if clean then (if job.vip then 4 else 2) else 1,
                 clean = if clean then 1 else 0, bonuses = if won then 1 else 0 })
        endJob("release")   -- leaves the body where it fell
        local text = if ambush then string.format(client.trap, paid)
            elseif clean then string.format(client.clean, paid)
            else string.format(client.sloppy, table.concat(faults, ", "), paid)
        if won then text ..= " " .. string.format(client.bonus, extra) end
        if guardPay > 0 then text ..= " " .. string.format(client.muscle, guardPay) end
        if rank() > before then
            text ..= " You've moved up: " .. RANKS[rank()][2] .. "."
            if before == 1 then text ..= " Expect VIP work." end
        end
        say(text)
    else
        if job.state ~= "owed" then say("Transfer delayed. The money is coming.") end
        job.state, job.wait = "owed", 10
    end
end

-- where a world point is on screen (0..1), or nil
local function onScreen(x, y, z)
    local bx, by = buffer.create(4), buffer.create(4)
    if native("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, bx, by) ~= true then return nil end
    return buffer.readf32(bx, 0), buffer.readf32(by, 0)
end

local fovLog, mark_t = 0, 0
local function spot(dt)
    mark_t += dt
    mark = nil
    local x, y, z = coords(job.ped)
    if not x then return end
    local sx, sy = onScreen(x, y, z + 0.4)
    if job.spotted then
        local hx, hy = onScreen(x, y, z + 1.1)
        local px, py = coords(playerPed())
        if hx and px then
            mark = { x = hx, y = hy, t = (mark_t or 0), dist = math.floor(math.sqrt((x - px) ^ 2 + (y - py) ^ 2)) }
        end
        return
    end
    local fov = native("CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32")
    local centred = sx and math.abs(sx - 0.5) < 0.08 and math.abs(sy - 0.5) < 0.12
    fovLog -= dt
    if centred and fovLog <= 0 then
        fovLog = 3
        vise.log("hitman: target centred, camera fov " .. tostring(fov))
    end
    if not (centred and fov and fov < 35) then job.hold = 0; return end
    job.hold = (job.hold or 0) + dt
    show("confirming target...", 0.5)
    if job.hold >= 1 then
        job.spotted = true
        pingTarget()
        say(job.client.id)
    end
end

local function update(dt)
    cast:tick(dt)
    GameUI.update()

    for i = #removing, 1, -1 do
        local r = removing[i]
        local b = buffer.create(4)
        buffer.writei32(b, 0, r.id)
        native("MAP::REMOVE_BLIP", "buf->", b)
        r.tries -= 1
        if buffer.readi32(b, 0) == 0 or r.tries <= 0 then table.remove(removing, i) end
    end

    if job and (job.state == "live" or job.state == "review") then watch() end
    if job and job.state == "review" then
        job.wait -= dt
        if job.wait <= 0 then payOut() end
    end

    mark = nil
    if job and job.state == "live" and exists(job.ped) then
        alarm()
        if not dead(job.ped) then
            if not photo then guardDuty(dt); stroll(dt) end
            if not photo then spot(dt) end
        end
    end

    if job and job.state == "offer" then
        job.wait -= dt
        if job.wait <= 0 then
            local client = job.client
            endJob()
            say(client.slow)
        end
    end

    if active and not job then
        nextOffer -= dt
        if nextOffer <= 0 then offer() end
    elseif job and job.state == "hunt" then
        local x, y = coords(playerPed())
        local reach = if job.ambush then 70 elseif job.indoor then 60 else 120   -- get close so the inside has loaded
        if x and math.sqrt((x - job.zone.x) ^ 2 + (y - job.zone.y) ^ 2) < reach then
            if job.ambush then spawnAmbush() else spawnCrowd() end
        end
        if x and job.state ~= "hunt" then stopRoute() end   -- you've arrived
    elseif job and job.state == "live" then
        for _, ped in cast:peds() do
            if exists(ped) and dead(ped) then
                if ped == job.ped then
                    killed()
                elseif table.find(job.guards, ped) then
                    continue   -- bodyguards are fair game
                else
                    record({ failed = 1, rep = -2 })
                    local client = job.client
                    endJob("release")
                    say(client.wrong)
                end
                return
            end
        end
        if not exists(job.ped) then
            local client = job.client
            endJob()
            say(client.slipped)
        end
    elseif job and job.state == "ambush" then
        local me = playerPed()
        local x, y = coords(me)
        local standing = 0
        for _, man in job.gunmen do
            if exists(man) and not dead(man) then standing += 1 end
        end
        if dead(me) then
            record({ failed = 1 })
            local client = job.client
            endJob()
            say(client.died)
        elseif standing == 0 then
            -- paid through the normal route, at half the fee
            job.terms, job.broken, job.won, job.downed = {}, {}, false, {}
            job.pay = math.floor(job.pay * 0.5)
            job.state, job.wait = "review", 8
            say(job.client.stand)
        elseif x and (x - job.zone.x) ^ 2 + (y - job.zone.y) ^ 2 > 220 ^ 2 then
            local client = job.client
            endJob("release")
            say(client.escaped)
        end
    elseif job and job.state == "owed" then
        job.wait -= dt
        if job.wait <= 0 then payOut() end
    end
end

vise.on_tick(function(dt)
    noticeLeft = math.max(0, noticeLeft - dt)
    clock += dt
    local pressed = vise.input.just_pressed("F8")
    if not vise.native.available() then
        if pressed then show("game functions unavailable, check vise.log") end
        return
    end
    if pressed then toggle() end
    phoneApp(dt)
    tileClick(dt)
    if tapped("F9") then takePhoto() end
    -- the game keeps reporting the phone as open after it's put away, so count down instead
    if job and job.photoWanted then
        job.photoWanted -= dt
        if job.photoWanted > 0 then
            show("photo in " .. math.ceil(job.photoWanted) .. "... put your phone away.", 0.5)
        else
            job.photoWanted = nil
            takePhoto()
        end
    end
    update(dt)
    updatePhoto(dt)
    inPhoto = if photo and job then { age = PHOTO_TIME - photo.left, left = photo.left, file = job.file,
        desc = job.target.desc, place = job.zone.name, fee = job.pay } else nil
end)

vise.on_unload(function(reason)
    if reason ~= "shutdown" then
        closePhoto()
        -- give the borrowed prompts their own words back
        pcall(vise.native.call, "VISE::_CLEAR_TEXT_LABEL", "u32->b", ZONE_LABEL)
        pcall(vise.native.call, "VISE::_CLEAR_TEXT_LABEL", "u32->b", TARGET_LABEL)
    end
    if app and reason ~= "shutdown" then pcall(vise.gameui.phone.app_remove, app) end
    if reason ~= "shutdown" then
        stopRoute()
        if job and job.pin then pcall(GameUI.remove_blip, job.pin) end
        if job and job.marker then pcall(GameUI.remove_blip, job.marker) end
    end
    if reason ~= "shutdown" and job and job.zoneBlip then
        local b = buffer.create(4)
        buffer.writei32(b, 0, job.zoneBlip)
        pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
    end
end)

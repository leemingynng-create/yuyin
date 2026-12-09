#!/usr/bin/env python3
"""生成演示用的「一整天」：Yuyin/demo-day.json 和英文的 demo-day.en.json（App 带 -demo 启动时用，不连家里的服务）。

地点、人名、对话都是编的。路线是苹果地图给的真实步行路线（demo-route.json，用 App 的 -route 开发参数取的），
所以画在地图上是贴着街道走的。时间都写成「当天第几分钟」，App 里再换成当天的时刻。
"""
import json, math, os

HERE = os.path.dirname(os.path.abspath(__file__))


def gcj(lat, lon):                       # 和 App 里的 gcj() 一样
    a, ee, x, y = 6378245.0, 0.00669342162296594323, lon - 105, lat - 35
    dlat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * math.sqrt(abs(x))
    dlat += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3
    dlat += (20 * math.sin(y * math.pi) + 40 * math.sin(y / 3 * math.pi)) * 2 / 3
    dlat += (160 * math.sin(y / 12 * math.pi) + 320 * math.sin(y * math.pi / 30)) * 2 / 3
    dlon = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * math.sqrt(abs(x))
    dlon += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3
    dlon += (20 * math.sin(x * math.pi) + 40 * math.sin(x / 3 * math.pi)) * 2 / 3
    dlon += (150 * math.sin(x / 12 * math.pi) + 300 * math.sin(x / 30 * math.pi)) * 2 / 3
    rad = lat / 180 * math.pi
    magic = 1 - ee * math.sin(rad) ** 2
    sq = math.sqrt(magic)
    return lat + dlat * 180 / ((a * (1 - ee)) / (magic * sq) * math.pi), lon + dlon * 180 / (a / sq * math.cos(rad) * math.pi)


def ungcj(lat, lon):                     # 地图上的坐标 → 手机给的那种坐标（App 画的时候会再换回去）
    wlat, wlon = lat, lon
    for _ in range(5):
        g = gcj(wlat, wlon)
        wlat += lat - g[0]; wlon += lon - g[1]
    return wlat, wlon


def dist(a, b):
    k = math.cos(math.radians(a[0]))
    return math.hypot((a[0] - b[0]) * 111320, (a[1] - b[1]) * 111320 * k)


def hm(s):
    h, m = s.split(":")
    return int(h) * 60 + int(m)


legs = [[ungcj(*p) for p in leg] for leg in json.load(open(os.path.join(HERE, "demo-route.json")))["legs"]]
track = []


def stay(t, p):
    track.append([hm(t), p[0], p[1]])


def walk(t0, t1, pts):
    a, b = hm(t0), hm(t1)
    cum = [0.0]
    for i in range(1, len(pts)):
        cum.append(cum[-1] + dist(pts[i - 1], pts[i]))
    for p, c in zip(pts, cum):
        track.append([round(a + (b - a) * c / cum[-1], 3), p[0], p[1]])


home, office, lunch = legs[0][0], legs[0][-1], legs[1][-1]
stay("07:20", home)
walk("08:22", "08:46", legs[0])                    # 去公司
walk("12:06", "12:13", legs[1])                    # 去吃饭
walk("12:52", "13:00", legs[2])                    # 回公司
walk("18:28", "18:40", legs[3])                    # 去湖边
walk("18:40", "19:22", legs[4] + legs[5])          # 沿湖散步
walk("19:22", "19:58", legs[6])                    # 走回家
stay("22:10", legs[6][-1])
track = [[t, round(la, 6), round(lo, 6)] for t, la, lo in track]

places = [["07:20", "青枫苑"], ["08:22", ""], ["08:46", "星桥大厦"], ["12:06", ""], ["12:13", "禾里小馆"], ["12:52", ""],
          ["13:00", "星桥大厦"], ["18:28", ""], ["18:40", "湖边步道"], ["19:22", ""], ["19:58", "青枫苑"]]

talks = [
    ("07:55", [("07:48", "今天降温了，你带件外套再出门。"), ("07:49", "咖啡豆快没了，周末记得买。"), ("07:51", "晚上想吃什么？要不我下班顺路买点菜。"),
               ("07:53", "那就番茄牛腩，再炒个青菜。"), ("07:55", "钥匙我放鞋柜上了啊。")]),
    ("08:36", [("08:31", "喂老陈，我大概八点五十到。"), ("08:32", "评审的材料我昨晚发群里了，你先看第三页。"), ("08:34", "对，就是排期那一页，我觉得有风险。"),
               ("08:36", "行，到了当面说。")]),
    ("10:04", [("09:30", "人齐了，先过一下这周的进度。"), ("09:33", "小周，上传那块上周说的重试，做完了吗？"), ("09:36", "做完了，断网再连上会自动补传，昨天测了两小时没丢。"),
               ("09:41", "耗电还是有点快，一天下来撑不到晚上。"), ("09:47", "那先把采样的间隔调一下，周三再看数据。"), ("09:55", "设计稿今天下午能出第二版。"),
               ("10:02", "好，今天就到这，有问题群里说。")]),
    ("11:20", [("11:12", "小周，这个接口你那边周四能给吗？"), ("11:14", "周四有点赶，周五上午行不行？"), ("11:17", "可以，那我先用假数据把页面搭起来。"),
               ("11:20", "好，文档我一会儿补上。")]),
    ("12:47", [("12:18", "老板，两份牛肉饭，一份不要香菜。"), ("12:22", "你上次说想搬去离公司近一点，看房了吗？"), ("12:26", "看了两套，一套朝北，一套要爬六楼。"),
               ("12:31", "朝北的冬天太冷了，我住过，真不行。"), ("12:36", "大刘说周六去攀岩，你来不来？"), ("12:40", "来啊，我都两个月没动了。"), ("12:45", "这家的汤不错，下次还来。")]),
    ("14:38", [("14:02", "这个排期我不同意，测试的时间被压没了。"), ("14:06", "上次就是这样赶出来的，上线第二天就回滚了。"), ("14:11", "我不是针对谁，我是说这个风险得有人担。"),
               ("14:17", "要么砍功能，要么往后挪一周，二选一。"), ("14:24", "好，那就砍掉导出，其他不动。"), ("14:31", "我把改完的排期今天发出来，大家明早确认。"),
               ("14:37", "辛苦各位，刚才我语气有点急，别介意。")]),
    ("16:27", [("16:20", "喂大刘，周六几点？"), ("16:22", "十点岩馆门口见，我带粉袋。"), ("16:25", "小周也来，三个人正好轮着打保护。"), ("16:27", "行，到时候见。")]),
    ("19:18", [("18:48", "今天开会有点上头，现在走走好多了。"), ("18:53", "你看那边的晚霞，跟昨天完全不一样。"), ("18:59", "其实我也知道不该那么急，但那个排期真的不行。"),
               ("19:05", "嗯，你说得对，下次我先私下聊。"), ("19:11", "走到那个亭子就往回吧，有点饿了。"), ("19:17", "牛腩要炖多久？我想早点吃上。")]),
    ("21:26", [("21:14", "今天走了一万多步，腿有点酸。"), ("21:17", "明天早上提醒我带充电线。"), ("21:21", "周六攀岩的鞋放哪了？"), ("21:25", "找到了，在阳台的箱子里。")]),
]

# 心率：几个关键点连起来，再加一点小抖动。开会吵起来的那段最高；走路时也高，但那是在活动。
K = [(440, 63), (465, 66), (468, 70), (475, 68), (500, 70), (504, 84), (510, 94), (524, 96), (528, 86), (540, 76),
     (565, 74), (570, 80), (575, 84), (590, 87), (600, 84), (606, 78), (625, 73), (670, 72), (674, 77), (680, 76), (684, 73),
     (724, 74), (728, 86), (733, 84), (738, 77), (760, 75), (768, 76), (772, 80), (776, 88), (781, 82), (790, 75),
     (830, 73), (838, 78), (842, 88), (846, 94), (851, 98), (857, 104), (862, 101), (866, 96), (872, 92), (878, 87), (884, 82), (895, 76),
     (930, 71), (975, 70), (980, 76), (987, 77), (992, 72), (1060, 72), (1106, 73), (1110, 84), (1118, 88), (1122, 86), (1140, 85), (1160, 86),
     (1164, 96), (1175, 104), (1190, 106), (1198, 100), (1203, 90), (1212, 78), (1230, 72), (1270, 68), (1274, 70), (1286, 68), (1300, 65), (1330, 61)]


def bpm(m):
    for (a, x), (b, y) in zip(K, K[1:]):
        if a <= m <= b:
            v = x + (y - x) * (m - a) / (b - a)
            return round(v + 1.3 * math.sin(m * 0.9) + 0.9 * math.sin(m * 0.37 + 1), 1)
    return K[-1][1]


# 英文那一份：同一条路线、同样的心率和时间，只把地名和每句话换成英文（界面是英文时 App 读 demo-day.en.json）
PLACES_EN = {"青枫苑": "Maple Court", "星桥大厦": "Starbridge Tower", "禾里小馆": "Hari's Diner", "湖边步道": "Lakeside Trail", "": ""}
EN = {
    "今天降温了，你带件外套再出门。": "It's colder today. Take a jacket before you head out.",
    "咖啡豆快没了，周末记得买。": "We're almost out of coffee beans. Remember to get some this weekend.",
    "晚上想吃什么？要不我下班顺路买点菜。": "What do you want for dinner? I can pick up groceries on my way back.",
    "那就番茄牛腩，再炒个青菜。": "Tomato beef stew then, and some stir-fried greens.",
    "钥匙我放鞋柜上了啊。": "I left the keys on the shoe cabinet.",
    "喂老陈，我大概八点五十到。": "Hey Dan, I'll be there around 8:50.",
    "评审的材料我昨晚发群里了，你先看第三页。": "I posted the review deck in the group last night. Look at page three first.",
    "对，就是排期那一页，我觉得有风险。": "Right, the schedule page. I think it's risky.",
    "行，到了当面说。": "OK, let's talk when I get in.",
    "人齐了，先过一下这周的进度。": "Everyone's here. Let's go through this week's progress.",
    "小周，上传那块上周说的重试，做完了吗？": "Zoe, the upload retry we talked about last week. Is it done?",
    "做完了，断网再连上会自动补传，昨天测了两小时没丢。": "Done. It re-sends by itself once the network is back. I tested for two hours yesterday and lost nothing.",
    "耗电还是有点快，一天下来撑不到晚上。": "Battery still drains a bit fast. It doesn't last until the evening.",
    "那先把采样的间隔调一下，周三再看数据。": "Then adjust the sampling interval first, and we'll look at the data on Wednesday.",
    "设计稿今天下午能出第二版。": "The second version of the design will be ready this afternoon.",
    "好，今天就到这，有问题群里说。": "Good, that's it for today. Questions go in the group.",
    "小周，这个接口你那边周四能给吗？": "Zoe, can you have this API ready by Thursday?",
    "周四有点赶，周五上午行不行？": "Thursday is tight. Would Friday morning work?",
    "可以，那我先用假数据把页面搭起来。": "Sure. I'll build the page with fake data for now.",
    "好，文档我一会儿补上。": "OK, I'll add the docs in a bit.",
    "老板，两份牛肉饭，一份不要香菜。": "Two beef rice bowls, please. One without cilantro.",
    "你上次说想搬去离公司近一点，看房了吗？": "You said you wanted to move closer to the office. Have you looked at places?",
    "看了两套，一套朝北，一套要爬六楼。": "Two so far. One faces north, the other is a sixth-floor walk-up.",
    "朝北的冬天太冷了，我住过，真不行。": "North-facing is too cold in winter. I've lived in one. Really not worth it.",
    "大刘说周六去攀岩，你来不来？": "Leo says climbing on Saturday. Are you coming?",
    "来啊，我都两个月没动了。": "I'm in. I haven't moved in two months.",
    "这家的汤不错，下次还来。": "The soup here is good. Let's come back.",
    "这个排期我不同意，测试的时间被压没了。": "I don't agree with this schedule. Testing time has been squeezed to nothing.",
    "上次就是这样赶出来的，上线第二天就回滚了。": "Last time we rushed it like this and rolled back the day after launch.",
    "我不是针对谁，我是说这个风险得有人担。": "This isn't about anyone. I'm saying someone has to own this risk.",
    "要么砍功能，要么往后挪一周，二选一。": "Either cut features or push it back a week. Pick one.",
    "好，那就砍掉导出，其他不动。": "OK, cut export and leave the rest.",
    "我把改完的排期今天发出来，大家明早确认。": "I'll send the revised schedule today. Please confirm tomorrow morning.",
    "辛苦各位，刚才我语气有点急，别介意。": "Thanks, everyone. I was a bit sharp just now, sorry about that.",
    "喂大刘，周六几点？": "Hey Leo, what time on Saturday?",
    "十点岩馆门口见，我带粉袋。": "Ten at the gym entrance. I'll bring the chalk bag.",
    "小周也来，三个人正好轮着打保护。": "Zoe's coming too. Three of us can take turns belaying.",
    "行，到时候见。": "Great, see you then.",
    "今天开会有点上头，现在走走好多了。": "I got worked up in that meeting today. Walking helps.",
    "你看那边的晚霞，跟昨天完全不一样。": "Look at that sunset. Nothing like yesterday's.",
    "其实我也知道不该那么急，但那个排期真的不行。": "I know I shouldn't have been so sharp, but that schedule really doesn't work.",
    "嗯，你说得对，下次我先私下聊。": "Yeah, you're right. Next time I'll talk to them in private first.",
    "走到那个亭子就往回吧，有点饿了。": "Let's turn back at the pavilion. I'm getting hungry.",
    "牛腩要炖多久？我想早点吃上。": "How long does the stew take? I'd like to eat early.",
    "今天走了一万多步，腿有点酸。": "Over ten thousand steps today. My legs are sore.",
    "明天早上提醒我带充电线。": "Remind me to take the charging cable tomorrow morning.",
    "周六攀岩的鞋放哪了？": "Where did I put my climbing shoes for Saturday?",
    "找到了，在阳台的箱子里。": "Found them, in the box on the balcony.",
}

hr = [[m, bpm(m)] for m in range(440, 1331, 2)]
km = sum(dist(track[i][1:], track[i + 1][1:]) for i in range(len(track) - 1)) / 1000
for name, say, where in (("demo-day.json", lambda s: s, lambda n: n), ("demo-day.en.json", EN.__getitem__, PLACES_EN.__getitem__)):
    segs = [{"a": hm(ls[0][0]), "b": hm(end) + 0.6, "lines": [[hm(t) + (i % 3) * 0.2, say(s)] for i, (t, s) in enumerate(ls)]} for end, ls in talks]
    out = {"track": track, "hr": hr, "places": [[hm(t), where(n)] for t, n in places], "segs": segs, "recorded_min": 13 * 60 + 40}
    p = os.path.join(HERE, "..", "Yuyin", name)
    json.dump(out, open(p, "w"), ensure_ascii=False, separators=(",", ":"))
    print(f"{os.path.normpath(p)}：{len(track)} 个位置点，走了 {km:.1f} 公里，{len(hr)} 个心率点，{len(segs)} 段 {sum(len(s['lines']) for s in segs)} 句，{os.path.getsize(p) / 1024:.0f} KB")

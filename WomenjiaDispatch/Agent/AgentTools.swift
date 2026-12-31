import Foundation

/// 交给 DeepSeek 的指令清单。想让它多会一件事，就在这里加一条，再到 AgentActions 里写怎么做。
@MainActor
enum AgentTools {
    static func all(services: [String]) -> [[String: Any]] {
        orders(services) + messages + people + view
    }

    private static let startNote = "上门时间，写成 2027-01-02 14:00"
    private static let orderNote = "单号，不传就是当前选中的单"
    private static let payWays = ["微信", "支付宝", "现金", "银行转账"]

    private static func orders(_ services: [String]) -> [[String: Any]] {
        [
            tool("add_order", "新增一张订单，马上生效。带了 staff 的话，派单这一步会另外请老板确认。", [
                "customer": text("客户称呼，例如 张女士"),
                "phone": text("客户电话，没说就不传"),
                "address": text("小区、路名或单位，不含楼栋房号。老客户没说地址就不传，软件会用上次的"),
                "room": text("楼栋、单元、房号"),
                "service": choice(services, "服务项目，没说就不传"),
                "start": text(startNote),
                "hours": number("时长，小时。没说就不传"),
                "quantity": number("平方数、次数这类数量。按小时的服务不传"),
                "staff": names("派给谁，没说就不传"),
                "price": number("总价，元。没说就不传，软件会按单价算"),
                "care": careTags,
                "repeat_weeks": whole("固定客户才传：每周来传 1，每两周传 2，每四周传 4"),
                "note": text("备注"),
            ], need: ["start"]),

            tool("assign_staff", "派单或改派。传进来的名单会替换原来的人。要老板确认。", [
                "order_no": whole(orderNote),
                "staff": names("员工名字"),
            ], need: ["staff"]),

            tool("edit_order", "改订单，只传要改的项。要老板确认。", [
                "order_no": whole(orderNote),
                "start": text(startNote),
                "hours": number("一共做几小时。只说“加钟”就用 extend_order"),
                "quantity": number("平方数、次数"),
                "price": number("总价，元"),
                "service": choice(services, "服务项目"),
                "customer": text("客户称呼"),
                "phone": text("客户电话"),
                "address": text("小区、路名或单位"),
                "room": text("楼栋、单元、房号"),
                "care": careTags,
                "note": text("备注"),
            ]),

            tool("extend_order", "加钟，在原来的时间后面再加几小时。要老板确认。", [
                "order_no": whole(orderNote),
                "hours": number("加几小时"),
            ], need: ["hours"]),

            tool("set_order_state", "标记做完、取消或恢复。要老板确认。", [
                "order_no": whole(orderNote),
                "state": choice(["完成", "取消", "恢复"], "改成什么"),
            ], need: ["state"]),

            tool("set_paid", "标记收没收到钱。要老板确认。", [
                "order_no": whole(orderNote),
                "paid": flag("true 是收到了，false 是还没收"),
                "method": choice(payWays, "怎么给的，没说就不传"),
            ], need: ["paid"]),

            tool("delete_order", "删掉一张单，30 天内能找回。客户不做了应该用取消，不要用删除。要老板确认。", [
                "order_no": whole(orderNote),
            ]),

            tool("stop_repeat", "固定客户以后不来了，停掉固定安排。要老板确认。", [
                "order_no": whole("这位固定客户的任意一张单"),
            ]),

            tool("find_orders", "查订单，可以按日期、员工、客户、收款情况筛。", [
                "from": text("开始日期 2027-01-02"),
                "to": text("结束日期 2027-01-02"),
                "staff": text("员工名字"),
                "customer": text("客户称呼、电话或小区"),
                "unpaid_only": flag("只看没收款的"),
            ]),

            tool("money_report", "查一个月的账：做了几单、收了多少、还有谁没给钱、每个员工做了多少小时。", [
                "month": text("月份 2027-01，没说就不传，查这个月"),
            ]),

            tool("undo", "撤销刚才那一步。", [:]),

            tool("answer_pending", "老板对“等确认的步骤”明确表态时用。老板没表态，绝不能替她同意。", [
                "agree": flag("同意传 true，不同意传 false"),
            ], need: ["agree"]),
        ]
    }

    private static let messages: [[String: Any]] = [
        tool("send_dispatch", "把派单内容复制好，老板去微信粘贴给员工。", [
            "staff": text("发给哪个员工。没说就不传，会打开发派单的页面"),
            "date": text("哪天的单 2027-01-02，没说就不传"),
        ]),

        tool("customer_message", "把发给客户的话复制好，老板去微信粘贴。", [
            "order_no": whole(orderNote),
            "kind": choice(["约好了", "提醒上门", "提醒付款", "问满不满意"], "说什么"),
        ], need: ["kind"]),
    ]

    private static let people: [[String: Any]] = [
        tool("add_staff", "新增员工，马上生效。", [
            "name": text("名字，例如 李阿姨"),
            "phone": text("电话"),
            "note": text("备注，例如会什么"),
        ], need: ["name"]),

        tool("add_customer", "新增客户，马上生效。新增订单时会自动建客户，不用再调这个。", [
            "name": text("称呼"),
            "phone": text("电话"),
            "address": text("小区、路名或单位"),
            "room": text("楼栋、单元、房号"),
            "care": careTags,
            "note": text("备注"),
        ], need: ["name"]),

        tool("find_customers", "查客户的地址和最近一次服务。", [
            "keyword": text("称呼、电话或小区"),
        ], need: ["keyword"]),

        tool("edit_person", "改员工或客户的资料，只传要改的项。要老板确认。", [
            "kind": choice(["员工", "客户"], "改哪一类"),
            "name": text("现在的名字"),
            "new_name": text("新名字"),
            "phone": text("新电话"),
            "address": text("新地址，只有客户有"),
            "room": text("新房号，只有客户有"),
            "note": text("新备注"),
            "left": flag("员工离职了就传 true"),
        ], need: ["kind", "name"]),

        tool("set_leave", "给员工记请假，按整天算。要老板确认。", [
            "staff": text("员工名字"),
            "from": text("从哪天 2027-01-02"),
            "to": text("到哪天 2027-01-02，只请一天就和 from 一样"),
        ], need: ["staff", "from"]),

        tool("free_staff", "查某个时间谁有空、派谁最合适。", [
            "start": text(startNote),
            "hours": number("要多少小时"),
            "order_no": whole("是为哪张单找人，有的话就传"),
        ], need: ["start"]),
    ]

    private static let view: [[String: Any]] = [
        tool("read_day", "左边单子切到某一天，并念出那天有哪些单。", [
            "date": text("日期 2027-01-02"),
        ], need: ["date"]),

        tool("check_issues", "查现在有哪些事要处理：没派人、撞单、没通知、没收钱这些。", [:]),

        tool("focus_staff", "左边和地图只看一个员工的单和路线。", [
            "staff": text("员工名字，看所有人就传 全部"),
        ], need: ["staff"]),

        tool("show_map", "移动地图。可以去固定范围，也可以去任何小区、路名，或某张单的位置。", [
            "place": text("金华市、婺城区、市区、当天的单，或具体地名"),
            "order_no": whole("看某张单的位置时传单号"),
        ]),

        tool("open_page", "打开某个页面。", [
            "page": choice(["新增订单", "发派单", "账本", "员工和客户", "固定客户", "拍本子录入", "设置"], "页面"),
        ], need: ["page"]),
    ]

    private static let careTags: [String: Any] = [
        "type": "array",
        "items": ["type": "string", "enum": Customer.careChoices] as [String: Any],
        "description": "家里要注意的，没说就不传",
    ]

    // MARK: 拼装

    private static func tool(
        _ name: String,
        _ about: String,
        _ fields: [String: [String: Any]],
        need: [String] = []
    ) -> [String: Any] {
        let parameters: [String: Any] = ["type": "object", "properties": fields, "required": need]
        let function: [String: Any] = ["name": name, "description": about, "parameters": parameters]
        return ["type": "function", "function": function]
    }

    private static func text(_ about: String) -> [String: Any] {
        ["type": "string", "description": about]
    }

    private static func number(_ about: String) -> [String: Any] {
        ["type": "number", "description": about]
    }

    private static func whole(_ about: String) -> [String: Any] {
        ["type": "integer", "description": about]
    }

    private static func flag(_ about: String) -> [String: Any] {
        ["type": "boolean", "description": about]
    }

    private static func choice(_ options: [String], _ about: String) -> [String: Any] {
        // 接口不收空的选项表
        options.isEmpty ? text(about) : ["type": "string", "enum": options, "description": about]
    }

    private static func names(_ about: String) -> [String: Any] {
        ["type": "array", "items": ["type": "string"], "description": about]
    }
}

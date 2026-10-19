package com.ruoyi.agent.tools;

import org.springframework.ai.tool.annotation.Tool;
import org.springframework.ai.tool.annotation.ToolParam;
import org.springframework.stereotype.Component;

import java.time.LocalDateTime;

@Component
public class AgentTools {

    @Tool(description = "获取当前日期和时间")
    public String currentTime() {
        return LocalDateTime.now().toString();
    }

    @Tool(description = "查询指定城市的天气")
    public String weather(@ToolParam(description = "城市名，例如 杭州") String city) {
        // 这里换成真实的天气 API / 数据库查询
        return city + "：晴，26°C，微风";
    }
}

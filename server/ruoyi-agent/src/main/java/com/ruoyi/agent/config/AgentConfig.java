package com.ruoyi.agent.config;

import com.ruoyi.agent.tools.AgentTools;
import org.springframework.ai.chat.client.ChatClient;
import org.springframework.ai.chat.client.advisor.MessageChatMemoryAdvisor;
import org.springframework.ai.chat.client.advisor.SimpleLoggerAdvisor;
import org.springframework.ai.chat.memory.ChatMemory;
import org.springframework.ai.chat.memory.InMemoryChatMemoryRepository;
import org.springframework.ai.chat.memory.MessageWindowChatMemory;
import org.springframework.ai.chat.model.ChatModel;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class AgentConfig {

    @Bean
    public ChatMemory chatMemory() {
        return MessageWindowChatMemory.builder()
            .chatMemoryRepository(new InMemoryChatMemoryRepository())
            .maxMessages(20)
            .build();
    }

    @Bean
    public ChatClient agent(@Qualifier("openAiChatModel")ChatModel chatModel, ChatMemory chatMemory, AgentTools tools) {
        return ChatClient.builder(chatModel)
            .defaultSystem("""
                        你是一个乐于助人的智能助手。
                        需要实时信息（时间、天气）时必须调用工具，不要编造。
                        回答简洁，使用中文。
                        """)
            .defaultTools(tools)
            .defaultAdvisors(
                MessageChatMemoryAdvisor.builder(chatMemory).build(),
                new SimpleLoggerAdvisor())
            .build();
    }
}

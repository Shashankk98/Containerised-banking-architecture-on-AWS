package com.banking;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.List;
import java.util.Map;

@RestController
public class BankingController {

    @GetMapping("/health")
    public Map<String, String> health() {
        return Map.of(
            "status", "UP",
            "service", "Banking App",
            "version", "1.0.0",
            "environment", "AWS ECS Fargate"
        );
    }

    @GetMapping("/api/accounts")
    public List<Map<String, Object>> getAccounts() {
        return List.of(
            Map.of("id", "ACC001", "holder", "Shashank B",
                   "type", "Savings", "balance", 125000.50),
            Map.of("id", "ACC002", "holder", "John Doe",
                   "type", "Current", "balance", 500000.00),
            Map.of("id", "ACC003", "holder", "Jane Smith",
                   "type", "Savings", "balance", 75000.75)
        );
    }

    @GetMapping("/api/transactions")
    public List<Map<String, Object>> getTransactions() {
        return List.of(
            Map.of("txnId", "TXN001", "from", "ACC001",
                   "to", "ACC002", "amount", 5000, "status", "SUCCESS"),
            Map.of("txnId", "TXN002", "from", "ACC002",
                   "to", "ACC003", "amount", 2500, "status", "SUCCESS"),
            Map.of("txnId", "TXN003", "from", "ACC003",
                   "to", "ACC001", "amount", 1000, "status", "PENDING")
        );
    }
}

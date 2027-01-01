/**
 * Tests for RJA_AiSummaryService. The platform prompt call cannot run in tests,
 * so a stub runner stands in for it.
 */
@IsTest
private class RJA_AiSummaryServiceTest {

    private class StubRunner implements RJA_AiSummaryService.PromptRunner {
        private final String response;
        private final Boolean fail;
        String lastTemplate;
        Id lastAccountId;

        StubRunner(String response, Boolean fail) {
            this.response = response;
            this.fail = fail;
        }

        public String run(String templateApiName, Id accountId) {
            lastTemplate = templateApiName;
            lastAccountId = accountId;
            if (fail) {
                throw new CalloutException('Prompt Builder not available');
            }
            return response;
        }
    }

    private static Id someAccountId() {
        return RJA_TestDataFactory.createAccount().Id;
    }

    @IsTest
    static void returnsTemplateOutputAndPassesAccountAndTemplateName() {
        Id acctId = someAccountId();
        StubRunner stub = new StubRunner('Real summary', false);
        RJA_AiSummaryService.runner = stub;

        Assert.areEqual('Real summary', RJA_AiSummaryService.generate(acctId));
        Assert.areEqual('rja_riskmgmtaIsummary', stub.lastTemplate);
        Assert.areEqual(acctId, stub.lastAccountId);
    }

    @IsTest
    static void blankOutputGivesMockResult() {
        RJA_AiSummaryService.runner = new StubRunner('   ', false);
        Assert.isTrue(RJA_AiSummaryService.generate(someAccountId()).startsWith(RJA_AiSummaryService.MOCK_PREFIX));
    }

    @IsTest
    static void failureGivesMockResult() {
        RJA_AiSummaryService.runner = new StubRunner(null, true);
        Assert.isTrue(RJA_AiSummaryService.generate(someAccountId()).startsWith(RJA_AiSummaryService.MOCK_PREFIX));
    }

    @IsTest
    static void platformRunnerNeverBreaksTheCaller() {
        // Uses the real runner. Where Prompt Builder is not set up this falls back to the mock;
        // where it is, we only require some text back.
        String result = RJA_AiSummaryService.generate(someAccountId());
        Assert.isFalse(String.isBlank(result));
    }
}

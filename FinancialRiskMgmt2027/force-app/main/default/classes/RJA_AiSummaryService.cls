/**
 * Produces the AI risk summary for an Account by running a Prompt Builder
 * flex prompt template.
 *
 * PLACEHOLDER: the template (rja_riskmgmtaIsummary, "Risk Management AI Summary")
 * currently returns a fixed mock result and will be rewritten later; this class
 * does not need to change when that happens. The only input is the Account record.
 *
 * If the template cannot be run (Prompt Builder not enabled, template not deployed,
 * or the call fails) a labelled mock result is returned instead, so the component
 * keeps working in every org.
 */
public with sharing class RJA_AiSummaryService {

    public static final String PROMPT_TEMPLATE_API_NAME = 'rja_riskmgmtaIsummary';
    public static final String MOCK_PREFIX = 'MOCK RESULT: ';

    /** Seam for the platform call, so tests can supply their own responses. */
    public interface PromptRunner {
        /** @return the template output, or null if it produced nothing */
        String run(String templateApiName, Id accountId);
    }

    @TestVisible
    private static PromptRunner runner = new PlatformPromptRunner();

    /**
     * @param accountId the Account the summary is about; passed to the template as Input:Account
     * @return the generated text, or a mock result if the template is unavailable
     */
    public static String generate(Id accountId) {
        try {
            String response = runner.run(PROMPT_TEMPLATE_API_NAME, accountId);
            return String.isBlank(response) ? mockResult(accountId) : response;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'RJA_AiSummaryService: prompt template unavailable, returning mock. ' + e.getMessage());
            return mockResult(accountId);
        }
    }

    /** Runs the template through the standard "Prompt Template" invocable action. */
    public class PlatformPromptRunner implements PromptRunner {
        public String run(String templateApiName, Id accountId) {
            Invocable.Action action = Invocable.Action.createCustomAction('generatePromptResponse', templateApiName);
            // The record input is passed by Id.
            action.setInvocationParameter('Input:Account', new Map<String, String>{ 'id' => accountId });
            List<Invocable.Action.Result> results = action.invoke();
            if (results.isEmpty() || !results[0].isSuccess()) {
                return null;
            }
            Object text = results[0].getOutputParameters().get('promptResponse');
            return text == null ? null : String.valueOf(text);
        }
    }

    private static String mockResult(Id accountId) {
        return MOCK_PREFIX + 'AI risk summary for account ' + accountId
            + ' is not available yet. This is placeholder text until the Risk Management AI Summary prompt is configured.';
    }
}

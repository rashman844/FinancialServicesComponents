/**
 * Calls the Prompt Builder template rja_financialreportextractor (Input:rja_file = ContentDocument Id).
 * Requires Einstein generative AI; kept separate so the rest of the package deploys without it.
 */
public with sharing class rja_finreportpromptcaller implements rja_finreportpromptservice {
    public String generate(Id contentDocumentId) {
        ConnectApi.EinsteinPromptTemplateGenerationsInput input = new ConnectApi.EinsteinPromptTemplateGenerationsInput();
        input.isPreview = false;
        input.additionalConfig = new ConnectApi.EinsteinLlmAdditionalConfigInput();
        input.additionalConfig.applicationName = 'PromptBuilderPreview';
        ConnectApi.WrappedValue fileValue = new ConnectApi.WrappedValue();
        fileValue.value = new Map<String, String>{ 'id' => contentDocumentId };
        input.inputParams = new Map<String, ConnectApi.WrappedValue>{ 'Input:rja_file' => fileValue };
        ConnectApi.EinsteinPromptTemplateGenerationsRepresentation res =
            ConnectApi.EinsteinLLM.generateMessagesForPromptTemplate('rja_financialreportextractor', input);
        if (res == null || res.generations == null || res.generations.isEmpty()) {
            throw new rja_finreportextractor.ExtractException('The prompt template returned no response.');
        }
        return res.generations[0].text;
    }
}

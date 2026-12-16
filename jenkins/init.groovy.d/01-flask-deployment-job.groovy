// Maakt bij het opstarten van Jenkins de pipeline-job "flask-deployment" aan
// (alleen als die nog niet bestaat). De stappen staan in de Jenkinsfile van de repo.
import jenkins.model.Jenkins
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import org.jenkinsci.plugins.workflow.job.properties.PipelineTriggersJobProperty
import hudson.plugins.git.GitSCM
import hudson.plugins.git.BranchSpec
import hudson.triggers.SCMTrigger

def jenkins = Jenkins.get()
def naam = 'flask-deployment'
def repo = System.getenv('REPO_URL') ?: 'https://github.com/Zkr-rrrr/flask-deployment.git'

if (jenkins.getItem(naam) == null) {
    def job = jenkins.createProject(WorkflowJob, naam)
    def scm = new GitSCM(GitSCM.createRepoList(repo, null), [new BranchSpec('*/main')], null, null, [])
    def definitie = new CpsScmFlowDefinition(scm, 'Jenkinsfile')
    definitie.setLightweight(true)
    job.setDefinition(definitie)
    // Elke 2 minuten GitHub controleren: een nieuwe commit start de pipeline automatisch
    job.addProperty(new PipelineTriggersJobProperty([new SCMTrigger('H/2 * * * *')]))
    job.setDescription('CI/CD van flask_app en flask_app_login: unit tests, Docker-build, deploy (5051/5556) en test.')
    job.save()
    println("[init] pipeline-job '${naam}' aangemaakt voor ${repo}")
} else {
    println("[init] pipeline-job '${naam}' bestaat al")
}

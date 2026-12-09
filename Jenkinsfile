pipeline {
    agent { label 'linux && docker' }

    options {
        timeout(time: 60, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '20', artifactNumToKeepStr: '10'))
        timestamps()
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }

    parameters {
        string(name: 'DOCKERHUB_USER', defaultValue: '',
               description: 'Docker Hub username or organization namespace for the image')
        booleanParam(name: 'PUSH_IMAGE', defaultValue: true,
                     description: 'Push image to Docker Hub (requires dockerhub-creds)')
    }

    environment {
        IMAGE_REPO = 'orders-api'
        MAVEN_OPTS = '-Xmx256m'
    }

    stages {
        stage('Checkout') {
            steps {
                cleanWs()
                script {
                    def namespace = params.DOCKERHUB_USER.trim()
                    if (!(namespace ==~ /[a-z0-9][a-z0-9_-]*/)) {
                        error('Set DOCKERHUB_USER to a valid lowercase Docker Hub namespace')
                    }
                    env.IMAGE_NAME = "${namespace}/${env.IMAGE_REPO}"
                }
                checkout scm
                sh 'pwd; ls -la; test -f pom.xml; git log -1 --oneline'
                script {
                    env.GIT_SHA = sh(script: 'git rev-parse --short HEAD', returnStdout: true).trim()
                    env.GIT_BRANCH_ = env.BRANCH_NAME ?: (env.GIT_BRANCH ?: 'unknown')
                    env.IMAGE_TAG = "git-${env.GIT_SHA}"
                    currentBuild.displayName = "#${env.BUILD_NUMBER} ${env.IMAGE_TAG}"
                    currentBuild.description = "branch ${env.GIT_BRANCH_}"
                }
            }
        }

        stage('Static checks') {
            parallel {
                stage('Lint Dockerfile') {
                    steps {
                        sh '''
                            docker run --rm -i hadolint/hadolint:latest-debian \
                                hadolint --no-fail - < Dockerfile | tee hadolint.txt
                        '''
                        archiveArtifacts artifacts: 'hadolint.txt', allowEmptyArchive: true
                    }
                }
                stage('Secret scan') {
                    steps {
                        sh '''
                            if grep -rInE '(AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{20,})' \
                              --exclude-dir=.git --exclude-dir=target .; then
                                echo 'Potential secret found'; exit 1
                            fi
                            echo 'No matching obvious secret patterns found'
                        '''
                    }
                }
            }
        }

        stage('Build & unit test') {
            steps {
                sh 'mvn -B clean verify'
            }
            post {
                always {
                    junit allowEmptyResults: true, testResults: 'target/surefire-reports/*.xml'
                    archiveArtifacts artifacts: 'target/*.jar', fingerprint: true, allowEmptyArchive: true
                }
            }
        }

        stage('Build image') {
            steps {
                sh '''
                    docker build \
                      --label "org.opencontainers.image.revision=${GIT_SHA}" \
                      --label "ci.build=${BUILD_NUMBER}" \
                      -t ${IMAGE_NAME}:${IMAGE_TAG} \
                      -t ${IMAGE_NAME}:build-${BUILD_NUMBER} .
                '''
            }
        }

        stage('Image smoke test') {
            steps {
                sh '''
                    docker rm -f smoke-${BUILD_NUMBER} 2>/dev/null || true
                    docker run -d --name smoke-${BUILD_NUMBER} \
                      -p 127.0.0.1:18080:8080 ${IMAGE_NAME}:${IMAGE_TAG}
                    for i in $(seq 1 30); do
                        if curl -fsS http://127.0.0.1:18080/health >/dev/null; then
                            echo 'Image smoke test PASSED'; exit 0
                        fi
                        sleep 3
                    done
                    echo 'Image smoke test FAILED'
                    docker logs smoke-${BUILD_NUMBER} || true
                    exit 1
                '''
            }
            post {
                always {
                    sh 'docker rm -f smoke-${BUILD_NUMBER} 2>/dev/null || true'
                }
            }
        }

        stage('Push image') {
            when {
                expression { return params.PUSH_IMAGE }
            }
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'dockerhub-creds',
                    usernameVariable: 'DH_USER',
                    passwordVariable: 'DH_TOKEN'
                )]) {
                    sh '''
                        echo "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                        docker push ${IMAGE_NAME}:${IMAGE_TAG}
                        docker push ${IMAGE_NAME}:build-${BUILD_NUMBER}
                        docker logout
                    '''
                }
            }
        }
    }

    post {
        success { echo "BUILD OK - image ${IMAGE_NAME}:${IMAGE_TAG}" }
        failure { echo 'BUILD FAILED - inspect stage logs and test reports' }
        unstable { echo 'BUILD UNSTABLE - review tests' }
        always {
            script {
                if (getContext(hudson.FilePath)) {
                    sh 'docker image prune -f || true'
                    cleanWs(notFailBuild: true)
                } else {
                    echo 'No workspace context; skipping Docker prune and workspace cleanup'
                }
            }
        }
    }
}

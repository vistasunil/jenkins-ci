pipeline {
    agent { label 'linux && docker' }

    options {
        timeout(time: 30, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '20', artifactNumToKeepStr: '10'))
        timestamps()
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }

    parameters {
        booleanParam(name: 'PUSH_IMAGE', defaultValue: true,
                     description: 'Push the image to the registry')
        booleanParam(name: 'RUN_UI_TESTS', defaultValue: true,
                     description: 'Run the Selenium smoke pack')
    }

    environment {
        REGISTRY   = 'docker.io'
        IMAGE_NAME = 'acmedevops/orders-api'
        DOCKER_CREDS = credentials('dockerhub-creds')   // exposes _USR and _PSW
    }

    stages {

        stage('Checkout') {
            steps {
                cleanWs()
                checkout scm
                script {
                    env.GIT_SHA     = sh(script: 'git rev-parse --short HEAD', returnStdout: true).trim()
                    env.GIT_BRANCH_ = sh(script: 'git rev-parse --abbrev-ref HEAD', returnStdout: true).trim()
                    env.IMAGE_TAG   = "git-${env.GIT_SHA}"
                    currentBuild.displayName = "#${env.BUILD_NUMBER} ${env.IMAGE_TAG}"
                    currentBuild.description = "branch ${env.GIT_BRANCH_}"
                }
                sh 'git log -1 --oneline'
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
                    }
                }
                stage('Secret scan') {
                    steps {
                        sh '''
                          # Fail the build if an obvious credential pattern is committed
                          if grep -rInE "(AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{20,})" \
                               --exclude-dir=.git . ; then
                            echo "Potential secret committed - failing the build"; exit 1
                          fi
                          echo "No obvious secrets found"
                        '''
                    }
                }
            }
        }

        stage('Build & unit test') {
            agent {
                docker {
                    image 'maven:3.9-eclipse-temurin-21'
                    reuseNode true
                    args '-v $HOME/.m2:/root/.m2'
                }
            }
            steps {
                sh 'mvn -B clean verify'
            }
            post {
                always {
                    junit allowEmptyResults: false, testResults: 'target/surefire-reports/*.xml'
                    archiveArtifacts artifacts: 'target/*.jar', fingerprint: true, allowEmptyArchive: true
                }
            }
        }

        stage('UI smoke tests') {
            when { expression { return params.RUN_UI_TESTS } }
            steps {
                sh '''
                  # Headless Selenium pack from Module 7 / Project 14
                  mvn -B -f ui-tests/pom.xml clean test -Pci -Dheadless=true || EXIT=$?
                  exit ${EXIT:-0}
                '''
            }
            post {
                always {
                    junit allowEmptyResults: true, testResults: 'ui-tests/target/surefire-reports/*.xml'
                    archiveArtifacts artifacts: 'ui-tests/target/screenshots/**', allowEmptyArchive: true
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
                    -t ${IMAGE_NAME}:build-${BUILD_NUMBER} \
                    .
                  docker images ${IMAGE_NAME}
                '''
            }
        }

        stage('Image smoke test') {
            steps {
                sh '''
                  docker rm -f smoke-${BUILD_NUMBER} 2>/dev/null || true
                  docker run -d --name smoke-${BUILD_NUMBER} -p 18080:8080 ${IMAGE_NAME}:${IMAGE_TAG}

                  for i in $(seq 1 20); do
                    if curl -fsS http://localhost:18080/health > /dev/null; then
                      echo "image smoke test PASSED"; exit 0
                    fi
                    sleep 3
                  done
                  echo "image smoke test FAILED"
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
                allOf {
                    expression { return params.PUSH_IMAGE }
                    anyOf { branch 'main'; branch 'release/*' }
                }
            }
            steps {
                withCredentials([usernamePassword(credentialsId: 'dockerhub-creds',
                                                  usernameVariable: 'DH_USER',
                                                  passwordVariable: 'DH_TOKEN')]) {
                    sh '''
                      echo "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                      docker push ${IMAGE_NAME}:${IMAGE_TAG}
                      docker push ${IMAGE_NAME}:build-${BUILD_NUMBER}
                      docker logout
                    '''
                }
                script {
                    env.PUSHED_IMAGE = "${env.IMAGE_NAME}:${env.IMAGE_TAG}"
                    echo "Published ${env.PUSHED_IMAGE}"
                }
            }
        }
    }

    post {
        success {
            echo "BUILD OK - image ${IMAGE_NAME}:${IMAGE_TAG}"
        }
        failure {
            echo "BUILD FAILED - see the published test report and console log"
        }
        unstable {
            echo "BUILD UNSTABLE - tests failed"
        }
        always {
            sh 'docker image prune -f || true'
            cleanWs(notFailBuild: true)
        }
    }
}
